-- SPDX-License-Identifier: Apache-2.0
/- Zstandard frames and blocks, RFC 8878 §3.1. -/
import Lutils.Compression.Zstd.Hash
import Lutils.Compression.Zstd.Literals
import Lutils.Compression.Zstd.Sequences

namespace Lutils.Compression
namespace Zstd

private def blockLimit : Nat := 131072

private structure Header where
  window : Nat
  size : Option Nat
  checked : Bool

/-- Parse the advertised sizes without allocating from them. A nonzero
dictionary ID requires external history that the archive filter lacks. -/
private def readHeader (data : ByteArray) (pos : Nat) : Except String (Header × Nat) := do
  let tag ← readLE data pos 1
  if tag &&& 8 != 0 then throw "reserved zstd frame bit"
  let single := tag &&& 32 != 0
  let field := tag / 64
  let sizeBytes := if field != 0 then 1 <<< field else if single then 1 else 0
  let dictBytes := if tag % 4 == 0 then 0 else 1 <<< (tag % 4 - 1)
  let descriptor ← readLE data (pos + 1) (if single then 0 else 1)
  let dictPos := pos + (if single then 1 else 2)
  if (← readLE data dictPos dictBytes) != 0 then throw "zstd dictionary required"
  let sizePos := dictPos + dictBytes
  let n ← readLE data sizePos sizeBytes
  let size := n + (if sizeBytes == 2 then 256 else 0)
  let base := 1 <<< (10 + descriptor / 8)
  let window := if single then size else base + base / 8 * (descriptor % 8)
  return (⟨window, if sizeBytes == 0 then none else some size, tag &&& 4 != 0⟩, sizePos + sizeBytes)

private def decodeFrame (data : ByteArray) (start : Nat) (out : ByteArray) :
    Except String (ByteArray × Nat) := do
  let (header, first) ← readHeader data start
  let frameStart := out.size
  let maxSize := min header.window blockLimit
  let mut tree : Option Huffman := none
  let mut history : History := {}
  let mut pos := first
  let mut output := out
  -- Even an empty block consumes a three-byte header.
  for _ in [:(data.size - first) / 3] do
    let tag ← readLE data pos 3
    let kind := tag / 2 % 4
    let size := tag / 8
    let body := pos + 3
    pos := body + (if kind == 1 then 1 else size)
    if size > maxSize then throw "oversized zstd block"
    if pos > data.size then throw "truncated zstd block"
    let limit := match header.size with
      | none => maxSize
      | some n => min maxSize (n - (output.size - frameStart))
    if kind < 2 && size > limit then throw "zstd frame size exceeded"
    match kind with
    | 0 => output := data.copySlice body output output.size size false
    | 1 =>
      let some byte := data[body]? | throw "missing zstd repeated byte"
      for _ in [:size] do output := output.push byte
    | 2 =>
      let block := data.extract body pos
      let (literals, nextTree, seqStart) ← decodeLiterals block tree limit
      let (bytes, nextHistory) ← decodeSequences block literals seqStart history
        frameStart header.window limit output
      tree := nextTree
      history := nextHistory
      output := bytes
    | _ => throw "reserved zstd block type"
    if tag % 2 == 1 then
      if let some n := header.size then
        if output.size - frameStart != n then throw "incorrect zstd frame size"
      if header.checked then
        let expected ← readLE data pos 4
        if (checksum output frameStart).toNat != expected then throw "incorrect zstd checksum"
        pos := pos + 4
      return (output, pos)
  throw "missing final zstd block"

private def writeLE (out : ByteArray) (value count : Nat) : ByteArray := Id.run do
  let mut bytes := out
  for i in [:count] do bytes := bytes.push (value >>> (8 * i)).toUInt8
  return bytes

/-- Use a 128 KiB window for large frames irrespective of total archive size. -/
private def frameHeader (size : Nat) : ByteArray :=
  let magic := ByteArray.mk #[0x28, 0xb5, 0x2f, 0xfd]
  if size < 256 then (magic.push 0x20).push size.toUInt8
  else if size < 65792 then writeLE (magic.push 0x60) (size - 256) 2
  else if size < 2 ^ 32 then writeLE ((magic.push 0x80).push 0x38) size 4
  else writeLE ((magic.push 0xc0).push 0x38) size 8

private def emitBlocks (data out : ByteArray) (start stop : Nat) (repeatByte : Option UInt8) :
    ByteArray := Id.run do
  let mut bytes := out
  for pos in [start:stop:blockLimit] do
    let size := min blockLimit (stop - pos)
    let last := if pos + size == data.size then 1 else 0
    let tag := 8 * size + (if repeatByte.isSome then 2 else 0) + last
    bytes := writeLE bytes tag 3
    match repeatByte with
    | some b => bytes := bytes.push b
    | none => bytes := data.copySlice pos bytes bytes.size size false
  return bytes

end Zstd
open Zstd

/-- Decode independent, concatenated frames. A skippable frame contributes
no history, dictionary, or bytes to the output. -/
def zstdDecode (data : ByteArray) : Except String ByteArray := do
  if data.isEmpty then throw "missing zstd frame"
  let mut pos := 0
  let mut out := ByteArray.empty
  for _ in [:data.size / 8 + 1] do
    let magic ← readLE data pos 4
    if magic == 0xfd2fb528 then
      let (bytes, stop) ← decodeFrame data (pos + 4) out
      out := bytes
      pos := stop
    else if magic / 16 == 0x184d2a5 then
      let size ← readLE data (pos + 4) 4
      pos := pos + 8 + size
      if pos > data.size then throw "truncated skippable zstd frame"
    else throw "invalid zstd frame magic"
    if pos == data.size then return out
  throw "truncated zstd frame"

/-- Encode a frame with raw blocks and run-length blocks. Split long runs
out of ordinary data to compress padding even across block boundaries. -/
def zstdEncode (data : ByteArray) : Except String ByteArray := do
  let mut out := frameHeader data.size
  if data.isEmpty then return writeLE out 1 3
  let mut raw := 0
  let mut runStart := 0
  for h : i in [:data.size] do
    if data[i + 1]? == some data[i] then continue
    if i + 1 - runStart >= 16 then
      out := emitBlocks data out raw runStart none
      out := emitBlocks data out runStart (i + 1) (some data[i])
      raw := i + 1
    runStart := i + 1
  return emitBlocks data out raw data.size none

#guard (zstdEncode ByteArray.empty).toOption ==
  some (ByteArray.mk #[0x28, 0xb5, 0x2f, 0xfd, 0x20, 0, 1, 0, 0])
#guard ((zstdEncode "head................tail".toUTF8).bind zstdDecode).toOption ==
  some "head................tail".toUTF8

-- Two overlapping matches with distinct transitions in all three default tables.
#guard (zstdDecode ⟨#[0x28, 0xb5, 0x2f, 0xfd, 0x20, 19, 0x75, 0, 0,
  0x30, 97, 98, 99, 88, 89, 90, 2, 0, 0xba, 0x30, 0x2c, 0xdc, 0x10]⟩).toOption ==
  some "abcabcabcabcXYZXYZX".toUTF8

-- A compressed table and two single-symbol tables, reused in the second block.
#guard (zstdDecode ⟨#[0x28, 0xb5, 0x2f, 0xfd, 0x20, 20, 0x4c, 0, 0,
  8, 97, 1, 0x94, 0x10, 0x3f, 0, 6, 0x3f,
  0x2d, 0, 0, 8, 98, 1, 0xfc, 0x3f]⟩).toOption == some "aaaaaaaaaabbbbbbbbbb".toUTF8

private def checkedFrame := ByteArray.mk #[0x28, 0xb5, 0x2f, 0xfd, 0x24, 3,
  0x19, 0, 0, 97, 98, 99, 0x99, 0x09, 0x77, 0xad]

#guard (zstdDecode (checkedFrame ++ ByteArray.mk #[0x50, 0x2a, 0x4d, 0x18, 1, 0, 0, 0, 7] ++
  checkedFrame)).toOption == some "abcabc".toUTF8
-- A repeat distance of four cannot reach into earlier frames.
#guard (zstdDecode (checkedFrame ++ checkedFrame ++ ByteArray.mk
  #[0x28, 0xb5, 0x2f, 0xfd, 0x20, 10, 0x3d, 0, 0, 0, 1, 0x54, 0, 0, 7, 1])).toOption.isNone
#guard (zstdDecode ((checkedFrame.extract 0 15).push 0)).toOption.isNone
#guard (zstdDecode ⟨#[0x28, 0xb5, 0x2f, 0xfd, 0x20, 3, 0x19, 0, 0, 97]⟩).toOption.isNone
#guard (zstdDecode ⟨#[0x28, 0xb5, 0x2f, 0xfd, 0x20, 8, 7, 0, 0]⟩).toOption.isNone

end Lutils.Compression
