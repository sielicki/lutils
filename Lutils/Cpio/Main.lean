-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.ByteUnits
import Lutils.Shared.Cli
import Lutils.Shared.FileType
import Lutils.Shared.Glob
import Lutils.Shared.RoundUp
import Lutils.Shared.TextApplet

namespace Lutils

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

-- The newc magic is followed by fixed-width ASCII hexadecimal fields.
private def newcMagic : ByteArray := "070701".toUTF8
private def fieldCount : Nat := 13
private def fieldWidth : Nat := 8
private def modeField : Fin fieldCount := ⟨1, by decide⟩
private def fileSizeField : Fin fieldCount := ⟨6, by decide⟩
private def nameSizeField : Fin fieldCount := ⟨11, by decide⟩

def headerSize : Nat := newcMagic.size + fieldCount * fieldWidth

-- The name includes its terminating NUL and at least one byte before it.
private def minNameSize : Nat := 2
private def nameSizeLimit : Nat := 8192

structure Header where
  mode : Nat
  size : Nat
  nameSize : Nat

private def hexDigit (b : UInt8) : Except String Nat := do
  let n := b.toNat
  if '0'.toNat ≤ n && n ≤ '9'.toNat then return n - '0'.toNat
  if 'A'.toNat ≤ n && n ≤ 'F'.toNat then return n - 'A'.toNat + 10
  if 'a'.toNat ≤ n && n ≤ 'f'.toNat then return n - 'a'.toNat + 10
  throw "damaged cpio file"

/-- Validate all thirteen newc fields, including those unused by listing and extraction. -/
def parseHeader (header : ByteArray) : Except String Header := do
  if header.size != headerSize then throw "short read"
  unless header.extract 0 newcMagic.size == newcMagic do throw "expected newc archive"
  let mut fields := Vector.replicate fieldCount 0
  for h : i in [:fieldCount] do
    let start := newcMagic.size + i * fieldWidth
    let mut value := 0
    for b in header.extract start (start + fieldWidth) do
      value := value * 16 + (← hexDigit b)
    fields := fields.set i value h.upper
  let length := fields[nameSizeField]
  if length < minNameSize || length >= nameSizeLimit then throw "invalid member name length"
  return ⟨fields[modeField], fields[fileSizeField], length⟩

/-- Strip leading slashes while preserving arbitrary non-UTF-8 name bytes. -/
def parseName (raw : ByteArray) : Except String ByteArray := do
  if raw[raw.size - 1]? != some 0 then throw "invalid member name"
  let mut start := 0
  for b in raw do
    if b != '/'.toNat.toUInt8 then break
    start := start + 1
  let name := raw.extract start (raw.size - 1)
  if name.data.contains 0 then throw "invalid member name"
  return name

def Header.isTrailer (header : Header) (name : ByteArray) : Except String Bool := do
  if name != "TRAILER!!!".toUTF8 then return false
  if header.size != 0 then throw "invalid trailer"
  return true

def recordAlignment : Nat := 4

def pad (count : Nat) : Nat := (recordAlignment - count % recordAlignment) % recordAlignment

def advance (offset count : Nat) : Nat := offset + count + pad count

/-- Both header and payload end on the first four-byte boundary covering their bytes. -/
theorem advance_spec (offset count : Nat) (aligned : offset % recordAlignment = 0) :
    offset + count ≤ advance offset count ∧
    advance offset count < offset + count + recordAlignment ∧
    advance offset count % recordAlignment = 0 := by
  unfold advance pad
  unfold recordAlignment at aligned ⊢
  omega

private def skipPadding (input : IO.FS.Stream) (offset count : Nat) : IO Nat := do
  discard <| cpioRead input (pad count)
  return advance offset count

/-- The summary counts even a partial final block, independently of newc alignment. -/
private def reportedBlocks (bytes : Nat) : Nat :=
  ceilDiv bytes ByteUnits.blockBytes

private theorem reportedBlocks_bounds (bytes : Nat) :
    bytes ≤ reportedBlocks bytes * 512 ∧ reportedBlocks bytes * 512 < bytes + 512 :=
  ceilDiv_bounds bytes (d := ByteUnits.blockBytes) (by decide)

#guard (options ["-i"]).toOption.isNone
#guard (options ["-it", "-Farchive", "--quiet", "--", "-name"]).toOption.any fun opts =>
  opts.listing && opts.source == "archive" && opts.quiet && opts.patterns == ["-name"]

private def sampleHeader (nameSize check : String) : ByteArray :=
  let zero := "00000000"
  ("070701" ++ String.join ["00000001", "000081a4", zero, zero, "00000001", zero,
    "000000AF", zero, zero, zero, zero, nameSize, check]).toUTF8

#guard headerSize == 110
#guard advance 0 113 == 116 && advance 0 116 == 116
#guard reportedBlocks 0 == 0 && reportedBlocks 1 == 1
#guard reportedBlocks 512 == 1 && reportedBlocks 513 == 2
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
  let patterns := opts.patterns.map fun raw => Glob.compile raw
  let input ← if opts.source == "-" then IO.getStdin
    else IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk opts.source .read
  let stdout ← IO.getStdout
  let mut offset := 0
  repeat
    let header ← IO.ofExcept (parseHeader (← cpioRead input headerSize))
    let name ← IO.ofExcept (parseName (← cpioRead input header.nameSize))
    offset ← skipPadding input offset (headerSize + header.nameSize)
    if ← IO.ofExcept (header.isTrailer name) then break
    let selected := patterns.isEmpty || patterns.any (fun pat => pat.matches name)
    if selected && opts.listing then
      -- Render only the display name. Pattern matching and payloads stay byte-exact.
      let display := (decodeLossy name).map fun c =>
        if c < ' ' || c == '\x7f' then '?' else c
      stdout.putStr (display ++ "\n")
    let emit := selected && !opts.listing &&
      FileStat.typeBits header.mode == FileStat.regularType
    let mut left := header.size
    while left > 0 do
      let bytes ← cpioRead input (min left ByteChunkSize.sixtyFourKiB.value.toNat)
      if emit then stdout.write bytes
      left := left - bytes.size
    offset ← skipPadding input offset header.size
  stdout.flush
  unless opts.quiet do IO.eprintln s!"{reportedBlocks offset} blocks"
  return exitOk

/-- Standalone entry point for `cpio`. -/
abbrev CpioApplet := AppletTag "cpio" runCpio

end Lutils
