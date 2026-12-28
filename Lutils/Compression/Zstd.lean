-- SPDX-License-Identifier: Apache-2.0
/- Zstandard frames and blocks, RFC 8878 §3.1. -/
import Lutils.Compression.Zstd.Hash
import Lutils.Compression.Zstd.Literals
import Lutils.Compression.Zstd.Sequences

namespace Lutils.Compression
namespace Zstd

private def frameMagic : Nat := 0xfd2fb528
private def magicBytes : Nat := 4
private def skippableMagic : Nat := 0x184d2a50
private def skippableMagicMask : Nat := 0xfffffff0
private def skippableSizeBytes : Nat := 4
private def skippableHeaderBytes : Nat := magicBytes + skippableSizeBytes
private def checksumBytes : Nat := 4

-- Frame header descriptor and window descriptor (RFC 8878 §3.1.1.1).
private def dictIDMask : Nat := 0x03
private def checksumFlag : Nat := 0x04
private def reservedFlag : Nat := 0x08
private def singleSegmentFlag : Nat := 0x20
private def contentSizeShift : Nat := 6
private def twoByteSizeBias : Nat := 256
private def twoByteSizeLimit : Nat := twoByteSizeBias + 2 ^ 16
private def fourByteSizeLimit : Nat := 2 ^ 32
private def minWindowLog : Nat := 10
private def windowMantissaBits : Nat := 3
private def windowSteps : Nat := 1 <<< windowMantissaBits

-- Block type values include their shift past the last-block flag.
private def blockLimit : Nat := 128 * 1024
private def blockHeaderBytes : Nat := 3
private def lastBlockFlag : Nat := 0x01
private def blockTypeMask : Nat := 0x06
private def rawBlock : Nat := 0x00
private def rleBlock : Nat := 0x02
private def compressedBlock : Nat := 0x04
private def blockSizeShift : Nat := 3

private structure Header where
  window : Nat
  size : Option Nat
  checked : Bool

/-- Parse the advertised sizes without allocating from them. A nonzero
dictionary ID requires external history that the archive filter lacks. -/
private def readHeader (data : ByteArray) (pos : Nat) : Except String (Header × Nat) := do
  let tag ← readLE data pos 1
  if tag &&& reservedFlag != 0 then throw "reserved zstd frame bit"
  let single := tag &&& singleSegmentFlag != 0
  let field := tag >>> contentSizeShift
  let sizeBytes := if field != 0 then 1 <<< field else if single then 1 else 0
  let dictIDFlag := tag &&& dictIDMask
  let dictBytes := if dictIDFlag == 0 then 0 else 1 <<< (dictIDFlag - 1)
  let descriptor ← readLE data (pos + 1) (if single then 0 else 1)
  let dictPos := pos + (if single then 1 else 2)
  if (← readLE data dictPos dictBytes) != 0 then throw "zstd dictionary required"
  let sizePos := dictPos + dictBytes
  let n ← readLE data sizePos sizeBytes
  let size := n + (if sizeBytes == 2 then twoByteSizeBias else 0)
  let base := 1 <<< (minWindowLog + (descriptor >>> windowMantissaBits))
  let window := if single then size else base + base / windowSteps * (descriptor % windowSteps)
  let checked := tag &&& checksumFlag != 0
  return (⟨window, if sizeBytes == 0 then none else some size, checked⟩, sizePos + sizeBytes)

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
  for _ in [:(data.size - first) / blockHeaderBytes] do
    let tag ← readLE data pos blockHeaderBytes
    let kind := tag &&& blockTypeMask
    let size := tag >>> blockSizeShift
    let body := pos + blockHeaderBytes
    pos := body + (if kind == rleBlock then 1 else size)
    if size > maxSize then throw "oversized zstd block"
    if pos > data.size then throw "truncated zstd block"
    let limit := match header.size with
      | none => maxSize
      | some n => min maxSize (n - (output.size - frameStart))
    if kind < compressedBlock && size > limit then throw "zstd frame size exceeded"
    if kind == rawBlock then
      output := data.copySlice body output output.size size false
    else if kind == rleBlock then
      let some byte := data[body]? | throw "missing zstd repeated byte"
      for _ in [:size] do output := output.push byte
    else if kind == compressedBlock then
      let block := data.extract body pos
      let (literals, nextTree, seqStart) ← decodeLiterals block tree limit
      let (bytes, nextHistory) ← decodeSequences block literals seqStart history
        frameStart header.window limit output
      tree := nextTree
      history := nextHistory
      output := bytes
    else throw "reserved zstd block type"
    if tag &&& lastBlockFlag != 0 then
      if let some n := header.size then
        if output.size - frameStart != n then throw "incorrect zstd frame size"
      if header.checked then
        let expected ← readLE data pos checksumBytes
        if (checksum output frameStart).toNat != expected then throw "incorrect zstd checksum"
        pos := pos + checksumBytes
      return (output, pos)
  throw "missing final zstd block"

/-- Use a 128 KiB window for large frames irrespective of total archive size. -/
private def frameHeader (size : Nat) : ByteArray :=
  let magic := writeLE ByteArray.empty frameMagic magicBytes
  let width : Nat := if size < twoByteSizeBias then 1
    else if size < twoByteSizeLimit then 2
    else if size < fourByteSizeLimit then 4 else 8
  let tag := width.log2 <<< contentSizeShift
  if width ≤ 2 then
    let value := if width == 2 then size - twoByteSizeBias else size
    writeLE (magic.push (tag ||| singleSegmentFlag).toUInt8) value width
  else
    let window := (blockLimit.log2 - minWindowLog) <<< windowMantissaBits
    writeLE ((magic.push tag.toUInt8).push window.toUInt8) size width

private def writeBlockHeader (out : ByteArray) (kind size : Nat) (last : Bool) : ByteArray :=
  let tag := (size <<< blockSizeShift) + kind + (if last then lastBlockFlag else 0)
  writeLE out tag blockHeaderBytes

private def emitRaw (data out : ByteArray) (start stop : Nat) : ByteArray :=
  if start >= stop then out
  else
    let size := stop - start
    let bytes := writeBlockHeader out rawBlock size (stop == data.size)
    data.copySlice start bytes bytes.size size false

private def commonLength (data : ByteArray) (prev pos stop : Nat) : Nat := Id.run do
  for i in [:stop - pos] do
    if data[prev + i]? != data[pos + i]? then return i
  return stop - pos

-- Encoder search and run-splitting thresholds.
private def minMatchLength : Nat := 8
private def minRunLength : Nat := 16
private def minHashSlots : Nat := 256
private def maxHashSlots : Nat := 32768
private def hashMultiplier : Nat := 251

/-- Keep the latest position for each three-byte hash. A collision can
only miss a match, since every candidate is compared byte for byte. -/
private def emitChunk (data out : ByteArray) (start stop : Nat) : ByteArray := Id.run do
  if stop - start < minMatchLength + 1 then return emitRaw data out start stop
  let mut seen := Array.replicate (min maxHashSlots (max minHashSlots (stop - start))) stop
  let mut raw := start
  let mut bytes := out
  for pos in [start:stop - (minMatchLength - 1)] do
    if pos < raw then continue
    let some a := data[pos]? | break
    let some b := data[pos + 1]? | break
    let some c := data[pos + 2]? | break
    let key := ((a.toNat * hashMultiplier + b.toNat) * hashMultiplier + c.toNat) % seen.size
    if h : key < seen.size then
      let prev := seen[key]
      seen := seen.set key pos
      if prev >= pos then continue
      let length := commonLength data prev pos stop
      if length < minMatchLength then continue
      let count := pos - raw
      let some seq := singleSequence count (pos - prev) length | continue
      let (tag, width) := rawLiteralHeader count
      let last := pos + length == data.size
      -- Reserve space for another block header if a tail remains.
      let overhead := width + seq.size
      if overhead + (if pos + length < stop then blockHeaderBytes else 0) >= length then continue
      let header := writeBlockHeader bytes compressedBlock (count + overhead) last
      bytes := writeLE header tag width
      bytes := data.copySlice raw bytes bytes.size count false
      bytes := seq.copySlice 0 bytes bytes.size seq.size false
      raw := pos + length
  return emitRaw data bytes raw stop

private def emitBlocks (data out : ByteArray) (start stop : Nat) (repeatByte : Option UInt8) :
    ByteArray := Id.run do
  let mut bytes := out
  for pos in [start:stop:blockLimit] do
    let next := min stop (pos + blockLimit)
    match repeatByte with
    | some b =>
      bytes := (writeBlockHeader bytes rleBlock (next - pos) (next == data.size)).push b
    | none => bytes := emitChunk data bytes pos next
  return bytes

end Zstd
open Zstd

/-- Decode independent, concatenated frames. A skippable frame contributes
no history, dictionary, or bytes to the output. -/
def zstdDecode (data : ByteArray) : Except String ByteArray := do
  if data.isEmpty then throw "missing zstd frame"
  let mut pos := 0
  let mut out := ByteArray.empty
  -- An empty skippable frame is the shortest legal frame.
  for _ in [:data.size / skippableHeaderBytes + 1] do
    let magic ← readLE data pos magicBytes
    if magic == frameMagic then
      let (bytes, stop) ← decodeFrame data (pos + magicBytes) out
      out := bytes
      pos := stop
    else if magic &&& skippableMagicMask == skippableMagic then
      let size ← readLE data (pos + magicBytes) skippableSizeBytes
      pos := pos + skippableHeaderBytes + size
      if pos > data.size then throw "truncated skippable zstd frame"
    else throw "invalid zstd frame magic"
    if pos == data.size then return out
  throw "truncated zstd frame"

/-- Split long byte runs out of the input, then encode repeated strings
between runs as matches and store the remaining bytes literally. -/
def zstdEncode (data : ByteArray) : Except String ByteArray := do
  let mut out := frameHeader data.size
  if data.isEmpty then return writeBlockHeader out rawBlock 0 true
  let mut raw := 0
  let mut runStart := 0
  for h : i in [:data.size] do
    if data[i + 1]? == some data[i] then continue
    if i + 1 - runStart >= minRunLength then
      out := emitBlocks data out raw runStart none
      out := emitBlocks data out runStart (i + 1) (some data[i])
      raw := i + 1
    runStart := i + 1
  return emitBlocks data out raw data.size none

#guard (zstdEncode ByteArray.empty).toOption ==
  some (ByteArray.mk #[0x28, 0xb5, 0x2f, 0xfd, 0x20, 0, 1, 0, 0])
#guard ((zstdEncode "head................tail".toUTF8).bind zstdDecode).toOption ==
  some "head................tail".toUTF8

-- A distance-three match copies nine bytes from an initial three literals.
#guard (zstdEncode "abcabcabcabc".toUTF8).toOption == some (ByteArray.mk
  #[0x28, 0xb5, 0x2f, 0xfd, 0x20, 12, 0x55, 0, 0, 0x18, 97, 98, 99, 1, 0x54, 3, 2, 6, 6])

private def repeatedText := "0123456789abcdefghijklmnopqrstu!".toUTF8
#guard (let input := repeatedText ++ repeatedText ++ repeatedText ++ "tail".toUTF8
        match zstdEncode input with
        | .ok bytes => bytes.size < input.size && (zstdDecode bytes).toOption == some input
        | _ => false)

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
