-- SPDX-License-Identifier: Apache-2.0
import Lutils.Tar.Options

namespace Lutils.Tar

private structure UserId where
  value : Nat

private structure GroupId where
  value : Nat

private structure Attributes where
  mode : Nat
  uid : Nat
  gid : Nat
  mtime : Nat

@[extern "lu_tar_attributes"] private opaque attributes (name : @& String) : IO Attributes
@[extern "lu_readlink"] private opaque linkBytes (name : @& String) : IO ByteArray

private def zeroes (count : Nat) : ByteArray := ByteArray.mk (Array.replicate count 0)

private theorem zeroes_size (count : Nat) : (zeroes count).size = count :=
  Array.size_replicate

private def padding (size block : Nat) : ByteArray :=
  zeroes ((block - size % block) % block)

/-- Member data and the final archive each need less than one extra block. -/
private theorem padding_alignment (size block : Nat) (h : 0 < block) :
    (padding size block).size < block ∧ (size + (padding size block).size) % block = 0 := by
  rw [padding, zeroes_size]
  refine ⟨Nat.mod_lt _ h, ?_⟩
  calc
    _ = (size % block + (block - size % block)) % block := by
      rw [Nat.add_mod, Nat.add_mod (size % block) (block - size % block)]
      simp only [Nat.mod_mod]
    _ = 0 := by rw [Nat.add_sub_of_le (Nat.le_of_lt (Nat.mod_lt size h)), Nat.mod_self]

private def padded (value : ByteArray) (width : Nat) : Except String ByteArray :=
  if value.size > width then .error "name too long for USTAR header"
  else .ok (value ++ zeroes (width - value.size))

private theorem padded_size {value bytes : ByteArray} {width : Nat}
    (h : padded value width = .ok bytes) : bytes.size = width := by
  unfold padded at h
  split at h
  · cases h
  · cases h
    rw [ByteArray.size_append, zeroes_size]
    omega

private def octal (value width : Nat) : Except String ByteArray := do
  let mut n := value
  let mut out : List UInt8 := [0]
  for _ in [:width - 1] do
    out := (48 + n % 8).toUInt8 :: out
    n := n / 8
  if n != 0 then throw "number too large for USTAR header"
  return ByteArray.mk out.toArray

private def splitName (name : String) : String × String := Id.run do
  if name.utf8ByteSize ≤ 100 then return ("", name)
  let mut leaf := ""
  let mut first := true
  let mut rest := (name.splitOn "/").reverse
  while !rest.isEmpty do
    let next := rest.headD ""
    rest := rest.tail
    leaf := if first then next else next ++ "/" ++ leaf
    first := false
    let parent := "/".intercalate rest.reverse
    if !leaf.isEmpty && !parent.isEmpty && parent.utf8ByteSize ≤ 155 then return (parent, leaf)
  return ("", name)

private def header (name : String) (kind : UInt8) (target : ByteArray)
    (mode : Nat) (uid : UserId) (gid : GroupId) (size mtime : Nat) : Except String ByteArray := do
  let (parent, leaf) := splitName name
  let mut bytes ← padded leaf.toUTF8 100
  for number in [mode, uid.value, gid.value] do bytes := bytes ++ (← octal number 8)
  bytes := bytes ++ (← octal size 12) ++ (← octal mtime 12)
  bytes := (bytes ++ "        ".toUTF8).push kind
  bytes := bytes ++ (← padded target 100) ++ "ustar\x0000".toUTF8
  bytes := bytes ++ zeroes 64 ++ (← octal 0 8) ++ (← octal 0 8)
  bytes := bytes ++ (← padded parent.toUTF8 155) ++ zeroes 12
  let checksum := bytes.toList.foldl (fun sum b => sum + b.toNat) 0
  let field := (← octal checksum 7).push 32
  return field.copySlice 0 bytes 148 8 false

#guard match header "f" 48 .empty 0o644 ⟨0⟩ ⟨0⟩ 1 0 with
  | .ok bytes => bytes.size == 512 && bytes.extract 148 156 == "007344\x00 ".toUTF8
  | .error _ => false
#guard (padded "é".toUTF8 1).toOption.isNone
#guard (octal 0o10000000 8).toOption.isNone
#guard (padding 512 512).size == 0
#guard (padding 10241 10240).size == 10239

private partial def addEntry (opts : Options) (name : String) (archive : ByteArray) :
    IO ByteArray := do
  let path : System.FilePath := name
  let kind := (← path.symlinkMetadata).type
  let ⟨mode, uid, gid, stamp⟩ ← attributes name
  let mode := if opts.writable then mode ||| 146 else mode
  let mtime := opts.mtime.getD stamp
  let name := if kind == .dir && !name.endsWith "/" then name ++ "/" else name
  if opts.verbose then
    if opts.archive == "-" then IO.eprintln name else IO.println name
  let mut contents := ByteArray.empty
  let mut link := ByteArray.empty
  let mut tag : UInt8 := 48
  match kind with
  | .dir => tag := 53
  | .file => contents ← IO.FS.readBinFile path
  | .symlink =>
      tag := 50
      link ← linkBytes path.toString
      if !opts.transforms.isEmpty then
        let some target := String.fromUTF8? link | throw (IO.userError "invalid UTF-8 link")
        link := (← IO.ofExcept (opts.transform target)).toUTF8
  | _ => throw (IO.userError s!"unsupported file type: {name}")
  -- Lookup uses the source name. Only the stored name changes.
  let transformed ← IO.ofExcept (opts.transform name)
  if transformed.isEmpty || transformed.startsWith "/" || (transformed.splitOn "/").contains ".." then
    throw (IO.userError s!"unsafe transformed member name: {transformed}")
  let owner : UserId := ⟨opts.owner.getD uid⟩
  let group : GroupId := ⟨opts.group.getD gid⟩
  let h ← IO.ofExcept (header transformed tag link mode owner group contents.size mtime)
  let mut out := archive ++ h ++ contents ++ padding contents.size 512
  if kind == .dir then
    let children := ((← path.readDir).toList.map (·.fileName)).mergeSort
    for child in children do out ← addEntry opts (name ++ child) out
  return out

def create (opts : Options) : IO ByteArray := do
  if opts.names.isEmpty then throw (IO.userError "refusing to create an empty archive")
  let mut data := ByteArray.empty
  for name in opts.names do
    if name.startsWith "/" || (name.splitOn "/").contains ".." then
      throw (IO.userError s!"expected a relative member path: {name}")
    data ← addEntry opts name data
  data := data ++ zeroes 1024
  data := data ++ padding data.size 10240
  opts.codec.apply data true

end Lutils.Tar
