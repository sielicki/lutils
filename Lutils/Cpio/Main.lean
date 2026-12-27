-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli
import Lutils.Shared.TextApplet

namespace Lutils

@[extern "lu_cpio_glob"] private opaque cpioMatch (pattern : @& String)
    (nulName : @& ByteArray) : IO Bool

private def cpioRead (input : IO.FS.Stream) (count : Nat) : IO ByteArray := do
  let mut bytes := ByteArray.empty
  while bytes.size < count do
    let chunk ← input.read (count - bytes.size).toUSize
    if chunk.isEmpty then throw (IO.userError "short read")
    bytes := bytes ++ chunk
  return bytes

namespace Cpio

structure Options where
  listing : Bool
  source : String
  quiet : Bool
  patterns : List String

open scoped TextApplet in
def options (args : List String) : Except String Options := do
  let opts ← cli% args ["-t", "-i", "-it", "-ti", "--list", "--extract", "--to-stdout",
    "--quiet", "-F" : required]
  let listing := ["-t", "--list", "-it", "-ti"].any opts.has
  unless listing || ((opts.has "-i" || opts.has "--extract") && opts.has "--to-stdout") do
    throw "expected -t or -i --to-stdout"
  return ⟨listing, opts.get "-F" "-", opts.has "--quiet", opts.operands⟩

def headerSize : Nat := 110

structure Header where
  mode : Nat
  size : Nat
  nameSize : Nat

/-- Validate all thirteen newc fields, including those unused by listing and extraction. -/
def parseHeader (header : ByteArray) : Except String Header := do
  if header.size != headerSize then throw "short read"
  unless header.extract 0 6 == "070701".toUTF8 do throw "expected newc archive"
  let mut fields : Vector Nat 13 := Vector.replicate 13 0
  for h : i in [:13] do
    let mut value := 0
    for b in header.extract (6 + i * 8) (14 + i * 8) do
      let n := b.toNat
      if 48 ≤ n && n ≤ 57 then value := value * 16 + (n - 48)
      else if 65 ≤ n && n ≤ 70 then value := value * 16 + (n - 55)
      else if 97 ≤ n && n ≤ 102 then value := value * 16 + (n - 87)
      else throw "damaged cpio file"
    fields := fields.set i value h.upper
  let length := fields[11]
  if length < 2 || length >= 8192 then throw "invalid member name length"
  return ⟨fields[1], fields[6], length⟩

/-- Strip leading slashes while preserving arbitrary non-UTF-8 name bytes. -/
def parseName (raw : ByteArray) : Except String ByteArray := do
  if raw[raw.size - 1]? != some 0 then throw "invalid member name"
  let mut start := 0
  for b in raw do
    if b != 47 then break
    start := start + 1
  let name := raw.extract start (raw.size - 1)
  if name.data.contains 0 then throw "invalid member name"
  return name

def Header.isTrailer (header : Header) (name : ByteArray) : Except String Bool := do
  if name != "TRAILER!!!".toUTF8 then return false
  if header.size != 0 then throw "invalid trailer"
  return true

def pad (count : Nat) : Nat := (4 - count % 4) % 4

def advance (offset count : Nat) : Nat := offset + count + pad count

/-- Both header and payload end on the first four-byte boundary covering their bytes. -/
theorem advance_spec (offset count : Nat) (aligned : offset % 4 = 0) :
    offset + count ≤ advance offset count ∧ advance offset count < offset + count + 4 ∧
    advance offset count % 4 = 0 := by
  unfold advance pad
  omega

private def skipPadding (input : IO.FS.Stream) (offset count : Nat) : IO Nat := do
  discard <| cpioRead input (pad count)
  return advance offset count

#guard (options ["-i"]).toOption.isNone
#guard (options ["-it", "-Farchive", "--quiet", "--", "-name"]).toOption.any fun opts =>
  opts.listing && opts.source == "archive" && opts.quiet && opts.patterns == ["-name"]

private def sampleHeader (nameSize check : String) : ByteArray :=
  let zero := "00000000"
  ("070701" ++ String.join ["00000001", "000081a4", zero, zero, "00000001", zero,
    "000000AF", zero, zero, zero, zero, nameSize, check]).toUTF8

#guard (parseHeader (sampleHeader "00000002" "00000000")).toOption.any fun h =>
  h.mode == 0o100644 && h.size == 175 && h.nameSize == 2
#guard (parseHeader (sampleHeader "00002000" "00000000")).toOption.isNone
#guard match parseHeader (sampleHeader "00000001" "0000000g") with
  | .error msg => msg == "damaged cpio file"
  | _ => false
#guard (parseName (ByteArray.mk #[47, 47, 255, 0])).toOption == some (ByteArray.mk #[255])
#guard (parseName (ByteArray.mk #[97, 0, 0])).toOption.isNone
#guard (parseName "abc".toUTF8).toOption.isNone
#guard (Header.isTrailer ⟨0, 1, 11⟩ "TRAILER!!!".toUTF8).toOption.isNone

end Cpio

open Cpio in
def runCpio : Applet := TextApplet.run "cpio (-t | -i --to-stdout) [--quiet] [-F FILE] [PATTERN]..." fun args => do
  let opts ← IO.ofExcept (options args)
  let input ← if opts.source == "-" then IO.getStdin
    else IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk opts.source .read
  let stdout ← IO.getStdout
  let mut offset := 0
  repeat
    let header ← IO.ofExcept (parseHeader (← cpioRead input headerSize))
    let name ← IO.ofExcept (parseName (← cpioRead input header.nameSize))
    offset ← skipPadding input offset (headerSize + header.nameSize)
    if ← IO.ofExcept (header.isTrailer name) then break
    let selected ← if opts.patterns.isEmpty then pure true
      else
        let nulName := name.push 0
        opts.patterns.anyM (fun pat => cpioMatch pat nulName)
    if selected && opts.listing then
      -- Render only the display name. Pattern matching and payloads stay byte-exact.
      let display := (decodeLossy name).map fun c =>
        if c.toNat < 32 || c.toNat == 127 then '?' else c
      stdout.putStr (display ++ "\n")
    let emit := selected && !opts.listing && (header.mode &&& 0o170000) == 0o100000
    let mut left := header.size
    while left > 0 do
      let bytes ← cpioRead input (min left 65536)
      if emit then stdout.write bytes
      left := left - bytes.size
    offset ← skipPadding input offset header.size
  stdout.flush
  unless opts.quiet do IO.eprintln s!"{(offset + 511) / 512} blocks"
  return exitOk

/-- Standalone entry point for `cpio`. -/
abbrev CpioApplet := AppletTag "cpio" runCpio

end Lutils
