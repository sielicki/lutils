-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
import Lutils.Shared.BaseEncoding
import Lutils.Shared.Cli
import Lutils.Shared.ProofGuard
import Lutils.Shared.TextApplet

namespace Lutils

@[extern "lu_install_new"] private opaque saveDecoded (src dest : @& String)
    (mode : UInt32) (timestampsFrom : @& String) : IO Unit

namespace Uudecode

open scoped TextApplet in
private def parse (args : List String) : Except String TextApplet.Args := do
  let opts ← cli% args ["-o" : required]
  if opts.operands.length > 1 then throw "too many input files"
  return opts

private def uuMode (raw : String) : Except String UInt32 := do
  if raw.isEmpty then throw "missing mode"
  let mut mode := 0
  for c in raw.toList do
    unless '0' ≤ c && c ≤ '7' do throw "invalid mode"
    mode := mode * 8 + (c.toNat - 48)
    if mode > 0o7777 then throw "invalid mode"
  return (mode &&& 0o777).toUInt32

private def uuValue (c : Char) : Except String Nat := do
  unless 32 ≤ c.toNat && c.toNat ≤ 96 do throw "invalid encoded character"
  return (c.toNat - 32) % 64

-- Even a partial final group requires four valid characters.
private def decodeGroup (chars : List Char) : Except String (UInt8 × UInt8 × UInt8 × List Char) := do
  let a :: b :: c :: d :: more := chars | throw "short file"
  let x ← uuValue a
  let y ← uuValue b
  let z ← uuValue c
  let w ← uuValue d
  return ((x * 4 + y / 16).toUInt8, (y * 16 + z / 4).toUInt8, (z * 64 + w).toUInt8, more)

/-- Decode the payload of a classic line, stopping at its declared byte count. -/
def decodeGroups (out : ByteArray) (count : Nat) (chars : List Char) :
    Except String ByteArray :=
  match count with
  | 0 => .ok out
  | n + 1 =>
    match decodeGroup chars with
    | .error message => .error message
    | .ok (a, b, c, more) =>
      match n with
      | 0 => .ok (out.push a)
      | 1 => .ok ((out.push a).push b)
      | k + 2 => decodeGroups (((out.push a).push b).push c) k more

/-- Successful decoding adds exactly the declared byte count, including partial groups. -/
theorem decodeGroups_size (out : ByteArray) (count : Nat) (chars : List Char)
    (result : ByteArray) (h : decodeGroups out count chars = .ok result) :
    result.size = out.size + count := by
  cases count with
  | zero =>
    rw [decodeGroups] at h
    cases h
    rfl
  | succ n =>
    rw [decodeGroups] at h
    split at h
    · contradiction
    · cases n with
      | zero => cases h; simp
      | succ n =>
        cases n with
        | zero => cases h; simp
        | succ k =>
          have ih := decodeGroups_size _ k _ result h
          simp only [ByteArray.size_push] at ih
          omega
termination_by count
decreasing_by omega

#guard_proofs decodeGroups_size

private def decodeUuLine (out : ByteArray) (line : String) : Except String ByteArray := do
  let head :: rest := line.toList | throw "short file"
  let count ← uuValue head
  if count > 45 then throw "line too long"
  decodeGroups out count rest

private def decodeBase64 (bytes : ByteArray) : Except String ByteArray := do
  -- The shared decoder accepts concatenated Base64 streams. A single
  -- begin-base64 block permits padding only after its final digit.
  let mut padded := false
  for byte in bytes do
    if byte == 61 then padded := true
    else if padded then throw "data after base64 padding"
  let result := BaseEncoding.decode .base64 false bytes
  unless result.valid do throw "invalid base64"
  return result.bytes

private def decodeUuBody (lines : List String) (base64 : Bool) : Except String ByteArray := do
  let mut bytes := ByteArray.empty
  for line in lines do
    if base64 then
      if line == "====" then return ← decodeBase64 bytes
      bytes := bytes ++ line.toUTF8
    else
      if line == "end" then return bytes
      bytes ← decodeUuLine bytes line
  throw "short file"

private def stdoutTarget (target : String) : Bool := target == "-" || target == "/dev/stdout"

private structure Decoded where
  target : String
  mode : UInt32
  data : ByteArray

private def decode (opts : TextApplet.Args) (input : ByteArray) : Except String Decoded := do
  let some text := String.fromUTF8? input | throw "invalid encoded input"
  let lines := (text.replace "\r\n" "\n").splitOn "\n"
  let header :: body := lines.dropWhile (fun s =>
      !(s.startsWith "begin " || s.startsWith "begin-base64 "))
    | throw "no 'begin' line"
  let kind :: raw :: rest := header.splitOn " " | throw "invalid header"
  let mode ← uuMode raw
  let name := (" ".intercalate rest).trimAscii.copy
  let target := opts.get "-o" name
  if target.isEmpty then throw "missing output name"
  if !stdoutTarget target && opts.options.isEmpty then
    if name == "." || name == ".." || name.contains '/' || name.contains '\\' ||
        name.toList.any (fun c => c.toNat < 32 || c.toNat == 127) then
      throw "unsafe stored name"
  let data ← decodeUuBody body (kind == "begin-base64")
  return ⟨target, mode, data⟩

#guard decodeUuLine "x".toUTF8 "%86)C9&4`" = .ok "xabcde".toUTF8
#guard decodeUuLine ByteArray.empty "!80`a" = .error "invalid encoded character"
#guard decodeUuLine ByteArray.empty "!80`" = .error "short file"
#guard decodeUuLine ByteArray.empty "N" = .error "line too long"
#guard decodeUuBody ["QQ==", "Qg==", "===="] true = .error "data after base64 padding"
#guard decodeUuBody ["QQ==", "Qg=="] true = .error "short file"
#guard match decode {} "begin 644 ../x\n!".toUTF8 with
  | .error msg => msg == "unsafe stored name"
  | _ => false
#guard match decode {} "preamble\r\nbegin-base64 4751 file name\r\nQQ==\r\n====\r\n".toUTF8 with
  | .ok output => output.target == "file name" && output.mode == 0o751 && output.data == "A".toUTF8
  | _ => false

end Uudecode

def runUudecode : Applet := TextApplet.run "uudecode [-o OUTFILE] [INFILE]" fun args => do
  let opts ← IO.ofExcept (Uudecode.parse args)
  let input ← readOperandBytes (opts.operands.headD "-")
  let output ← IO.ofExcept (Uudecode.decode opts input)
  if Uudecode.stdoutTarget output.target then writeStdout output.data
  else
    -- Apply permissions via the descriptor. Never replace an existing output path.
    IO.FS.withTempDir fun dir => do
      let staged := dir / "decoded"
      IO.FS.writeBinFile staged output.data
      saveDecoded staged.toString output.target output.mode ""
  return exitOk

/-- Standalone entry point for `uudecode`. -/
abbrev UudecodeApplet := AppletTag "uudecode" runUudecode

end Lutils
