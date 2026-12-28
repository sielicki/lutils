-- SPDX-License-Identifier: Apache-2.0
/- XZ container, https://tukaani.org/xz/xz-file-format.txt -/
import Lutils.Compression.Bcj
import Lutils.Compression.Lzma
import Lutils.Shared.LegacySum
import Lutils.Shared.Sha2

namespace Lutils.Compression
namespace Xz

private def little32 (word : UInt32) : ByteArray :=
  ByteArray.mk #[word.toUInt8, (word >>> 8).toUInt8, (word >>> 16).toUInt8, (word >>> 24).toUInt8]

private def crc32 (data : ByteArray) : ByteArray := little32 (LegacySum.crc32b data)

private def withCRC (data : ByteArray) : ByteArray := data ++ crc32 data

private def crc64ReflectedPolynomial : UInt64 := 0xc96c5795d7870f42
private def crc64Initial : UInt64 := 0xffffffffffffffff

private def crc64Table : Vector UInt64 256 := Vector.ofFn fun i => Id.run do
  let mut word := UInt64.ofNat i.val
  for _ in [:8] do
    word := if word &&& 1 == 0 then word >>> 1 else (word >>> 1) ^^^ crc64ReflectedPolynomial
  return word

private def crc64 (data : ByteArray) : ByteArray :=
  let update (acc : UInt64) (byte : UInt8) :=
    let index := acc.toUInt8 ^^^ byte
    (acc >>> 8) ^^^ crc64Table[index.toNat]'(UInt8.toNat_lt index)
  let word := ~~~(foldBytes update crc64Initial data)
  little32 word.toUInt32 ++ little32 (word >>> 32).toUInt32

private inductive Check where
  | none | crc32 | crc64 | sha256

private def Check.id : Check → UInt8
  | .none => 0
  | .crc32 => 1
  | .crc64 => 4
  | .sha256 => 10

private def Check.parse (id : UInt8) : Except String Check :=
  if id == Check.id .none then .ok .none
  else if id == Check.id .crc32 then .ok .crc32
  else if id == Check.id .crc64 then .ok .crc64
  else if id == Check.id .sha256 then .ok .sha256
  else .error "unsupported XZ stream flags"

private def Check.flags (check : Check) : ByteArray :=
  ByteArray.mk #[0, check.id]

private def Check.size : Check → Nat
  | .none => 0
  | .crc32 => 4
  | .crc64 => 8
  | .sha256 => 32

private def Check.valid (check : Check) (data expected : ByteArray) : Bool :=
  match check with
  | .none => expected.isEmpty
  | .crc32 => expected == Xz.crc32 data
  | .crc64 => expected == Xz.crc64 data
  | .sha256 => hexEncode expected == Sha2.digest .sha256 data

private def headerMagic := ByteArray.mk #[0xfd, 0x37, 0x7a, 0x58, 0x5a, 0]
private def footerMagic := ByteArray.mk #[0x59, 0x5a]
private def streamCheckOffset := headerMagic.size + 1
private def streamHeaderSize := streamCheckOffset + 1 + Check.size .crc32
private def indexIndicator : UInt8 := 0
private def maxBackwardSize : Nat := 0xffffffff
private def wordBytes : Nat := 4

private def streamHeader (check : Check) : ByteArray :=
  headerMagic ++ withCRC check.flags

private def padding (n : Nat) : Nat := (wordBytes - n % wordBytes) % wordBytes

private def pad (data : ByteArray) : ByteArray :=
  data ++ ByteArray.mk (Array.replicate (padding data.size) 0)

/-- The footer stores the padded index length in words, excluding the CRC word. -/
private theorem backwardSize_exact (index : ByteArray) :
    ((pad index).size / wordBytes + 1) * wordBytes = (withCRC (pad index)).size := by
  have hcrc (data : ByteArray) : (crc32 data).size = wordBytes := by rfl
  have zeros : (ByteArray.mk (Array.replicate (padding index.size) (0 : UInt8))).size =
      padding index.size := by exact Array.size_replicate
  rw [withCRC, ByteArray.size_append, hcrc, pad, ByteArray.size_append, zeros]
  unfold padding wordBytes
  omega

private def maxVliBytes : Nat := 9
private def vliPayloadBits : Nat := 7
private def vliRadix : Nat := 1 <<< vliPayloadBits
private def vliContinuation : UInt8 := vliRadix.toUInt8

private def putVli (bytes : ByteArray) (n : Nat) : Except String ByteArray := do
  let mut out := bytes
  let mut value := n
  for _ in [:maxVliBytes] do
    if value < vliRadix then return out.push value.toUInt8
    out := out.push (value.toUInt8 ||| vliContinuation)
    value := value >>> vliPayloadBits
  throw "XZ integer exceeds 63 bits"

private def addRecord (records : ByteArray) (unpadded uncompressed : Nat) :
    Except String ByteArray := do
  putVli (← putVli records unpadded) uncompressed

/-- Each block determines one canonical index record. Rebuilding the trailer
also checks the record count, padding, both CRCs, backward size and flags. -/
private def trailer (check : Check) (count : Nat) (records : ByteArray) :
    Except String ByteArray := do
  let index := pad ((← putVli (ByteArray.mk #[indexIndicator]) count) ++ records)
  let backwardSize := index.size / wordBytes
  if backwardSize > maxBackwardSize then throw "XZ index too large"
  let footer := little32 backwardSize.toUInt32 ++ check.flags
  return withCRC index ++ crc32 footer ++ footer ++ footerMagic

private def byteAt (input : ByteArray) (pos : Nat) : Except String UInt8 :=
  if h : pos < input.size then .ok input[pos] else .error "truncated XZ input"

private def readVli (input : ByteArray) (pos : Nat) : Except String (Nat × Nat) := do
  let mut n := 0
  for i in [:maxVliBytes] do
    let b ← byteAt input (pos + i)
    if i != 0 && b == 0 then throw "noncanonical XZ integer"
    n := n + ((b.toNat % vliRadix) <<< (vliPayloadBits * i))
    if b < vliContinuation then return (n, pos + i + 1)
  throw "XZ integer exceeds 63 bits"

private def optionalSize (header : ByteArray) (pos : Nat) (present : Bool) :
    Except String (Option Nat × Nat) := do
  unless present do return (none, pos)
  let (n, next) ← readVli header pos
  return (some n, next)

private def checkZeros (data : ByteArray) (start stop : Nat) : Except String Unit := do
  if start > stop || stop > data.size then throw "invalid XZ field length"
  for i in [start:stop] do
    if (← byteAt data i) != 0 then throw "invalid XZ padding"

private inductive Filter where
  | delta (distance : Nat)
  | bcj (id offset : Nat)

private def deltaFilterId : Nat := 3
private def x86FilterId : Nat := 4
private def ia64FilterId : Nat := 6
private def armThumbFilterId : Nat := 8
private def riscvFilterId : Nat := 11
private def bcjOffsetBytes : Nat := 4
private def lzma2FilterId : UInt8 := 0x21

private def readFilter (header : ByteArray) (pos : Nat) : Except String (Filter × Nat) := do
  let (id, next) ← readVli header pos
  let (size, start) ← readVli header next
  if id == deltaFilterId && size == 1 then
    let prop ← byteAt header start
    return (.delta (prop.toNat + 1), start + 1)
  if id < x86FilterId || id > riscvFilterId || (size != 0 && size != bcjOffsetBytes) then
    throw "unsupported XZ filter"
  let mut offset := 0
  for i in [:size] do
    let byte ← byteAt header (start + i)
    offset := offset + (byte.toNat <<< (8 * i))
  let alignment :=
    if id == x86FilterId then 1
    else if id == ia64FilterId then 16
    else if id == armThumbFilterId || id == riscvFilterId then 2
    else 4
  if offset % alignment != 0 then throw "unaligned XZ branch filter"
  return (.bcj id offset, start + size)

private def undoDelta (distance : Nat) (input : ByteArray) : ByteArray := Id.run do
  let mut out := ByteArray.emptyWithCapacity input.size
  for byte in input do
    let prev := if h : 0 < distance ∧ distance ≤ out.size then
        out[out.size - distance]'(by omega)
      else 0
    out := out.push (prev + byte)
  return out

private def decodeFilters (filters : List Filter) (data : ByteArray) : Except String ByteArray :=
  filters.foldlM (fun bytes filter => match filter with
    | .delta distance => pure (undoDelta distance bytes)
    | .bcj id offset => bcjDecode id offset bytes) data

private structure BlockHeader where
  compressed : Option Nat
  uncompressed : Option Nat
  filters : List Filter
  dictionary : Nat

private def blockFlagsOffset : Nat := 1
private def nonFinalFilterMask : UInt8 := 0x03
private def reservedBlockFlags : UInt8 := 0x3c
private def compressedSizeFlag : UInt8 := 0x40
private def uncompressedSizeFlag : UInt8 := 0x80
private def maxDictionaryProperty : Nat := 40
private def maxDictionarySize : Nat := 0xffffffff

private def parseBlockHeader (header : ByteArray) : Except String BlockHeader := do
  let flags ← byteAt header blockFlagsOffset
  if flags &&& reservedBlockFlags != 0 then throw "invalid XZ block flags"
  let (compressed, afterC) ←
    optionalSize header (blockFlagsOffset + 1) (flags &&& compressedSizeFlag != 0)
  let (uncompressed, afterU) ← optionalSize header afterC (flags &&& uncompressedSizeFlag != 0)
  let mut pos := afterU
  let mut filters : List Filter := []
  -- Prepending the non-final filters gives the inverse order for decoding.
  for _ in [:(flags &&& nonFinalFilterMask).toNat] do
    let (filter, next) ← readFilter header pos
    filters := filter :: filters
    pos := next
  let (id, next) ← readVli header pos
  let (size, start) ← readVli header next
  if id != lzma2FilterId.toNat || size != 1 then throw "invalid XZ LZMA2 filter"
  let prop := (← byteAt header start).toNat
  if prop > maxDictionaryProperty then throw "invalid XZ dictionary size"
  let dictionary :=
    if prop == maxDictionaryProperty then maxDictionarySize
    else (2 + prop % 2) <<< (11 + prop / 2)
  checkZeros header (start + 1) header.size
  return { compressed, uncompressed, filters, dictionary }

/-- Return the restored bytes, unpadded size for the index and next block offset. -/
private def decodeBlock (input : ByteArray) (start : Nat) (units : UInt8) (check : Check) :
    Except String (ByteArray × Nat × Nat) := do
  let crcPos := start + wordBytes * units.toNat
  let payload := crcPos + Check.size .crc32
  if payload > input.size then throw "truncated XZ block header"
  let header := input.extract start crcPos
  if input.extract crcPos payload != crc32 header then throw "invalid XZ block header CRC"
  let info ← parseBlockHeader header
  let (raw, stop) ← lzma2Decode input payload info.dictionary
  if stop ≤ payload || stop > input.size || info.compressed.any (· != stop - payload) ||
      info.uncompressed.any (· != raw.size) then throw "invalid XZ block size"
  let data ← decodeFilters info.filters raw
  let checkPos := stop + padding stop
  checkZeros input stop checkPos
  let next := checkPos + check.size
  if next > input.size || !check.valid data (input.extract checkPos next) then
    throw "invalid XZ block check"
  return (data, stop - start + check.size, next)

private def appendBytes (out data : ByteArray) : ByteArray :=
  if out.isEmpty then data else data.copySlice 0 out out.size data.size false

private def decodeStream (input : ByteArray) (start : Nat) : Except String (ByteArray × Nat) := do
  let check ← Check.parse (← byteAt input (start + streamCheckOffset))
  let mut pos := start + streamHeaderSize
  if input.extract start pos != streamHeader check then throw "invalid XZ stream header"
  let mut out := ByteArray.empty
  let mut records := ByteArray.empty
  let mut count := 0
  -- Each block consumes at least one header byte. Ignore untrusted index counts.
  for _ in [pos:input.size] do
    let units ← byteAt input pos
    if units == indexIndicator then
      let expected ← trailer check count records
      let stop := pos + expected.size
      if input.extract pos stop != expected then throw "invalid XZ index or footer"
      return (out, stop)
    let (data, unpadded, next) ← decodeBlock input pos units check
    records ← addRecord records unpadded data.size
    out := appendBytes out data
    count := count + 1
    pos := next
  throw "missing XZ index"

private def maxPacketSize : Nat := 65536
private def compressedHeaderSize : Nat := 6
private def storedHeaderSize : Nat := 3
private def minRangePayloadSize : Nat := 5
private def compressedReset : UInt8 := 0xe0
private def storedReset : UInt8 := 1
private def storedContinue : UInt8 := 2
private def endMarker : UInt8 := 0
private def defaultProperties : UInt8 := 0x5d

/-- Both LZMA2 sizes are one-based, with the low 16 bits in big-endian order. -/
private def packetLength (size : Nat) : UInt8 × UInt8 :=
  (UInt8.ofNat ((size - 1) / 256), UInt8.ofNat (size - 1))

private theorem packetLength_exact (size : Nat) (lo : 1 ≤ size) (hi : size ≤ maxPacketSize) :
    (packetLength size).1.toNat * 256 + (packetLength size).2.toNat + 1 = size := by
  unfold maxPacketSize at hi
  change (size - 1) / 256 % 256 * 256 + (size - 1) % 256 + 1 = size
  omega

/-- Each compressed packet starts a fresh dictionary and models with
lc=3, lp=0, pb=2. Compare complete packet sizes before choosing. -/
private def encodePacket (out input : ByteArray) (pos count : Nat) : ByteArray := Id.run do
  let (hi, lo) := packetLength count
  let storedSize := count + storedHeaderSize
  if minRangePayloadSize + compressedHeaderSize < storedSize then
    let packed := lzmaEncodeChunk (input.extract pos (pos + count))
    if packed.size + compressedHeaderSize < storedSize then
      let (a, b) := packetLength packed.size
      let header := ByteArray.mk #[compressedReset, hi, lo, a, b, defaultProperties]
      return appendBytes (appendBytes out header) packed
  let header := ByteArray.mk #[if pos == 0 then storedReset else storedContinue, hi, lo]
  let bytes := appendBytes out header
  return input.copySlice pos bytes bytes.size count false

/-- Limit each input chunk to 64 KiB so either representation fits. -/
private def encodePackets (out input : ByteArray) : ByteArray := Id.run do
  let mut bytes := out
  for pos in [0:input.size:maxPacketSize] do
    let count := min maxPacketSize (input.size - pos)
    bytes := encodePacket bytes input pos count
  return bytes.push endMarker

/-- One LZMA2 filter with a 4 KiB dictionary, no optional sizes, and zero padding. -/
private def defaultBlockHeader := withCRC (ByteArray.mk #[2, 0, lzma2FilterId, 1, 0, 0, 0, 0])

end Xz
open Xz

/-- Write one CRC64 stream, compressing each packet when it saves space. -/
def xzEncode (input : ByteArray) : Except String ByteArray := do
  let header := streamHeader .crc64
  if input.isEmpty then return header ++ (← trailer .crc64 0 ByteArray.empty)
  let bytes := encodePackets (header ++ defaultBlockHeader) input
  let records ← addRecord ByteArray.empty (bytes.size - header.size + Check.size .crc64) input.size
  return pad bytes ++ crc64 input ++ (← trailer .crc64 1 records)

/-- Decode consecutive streams, permitting aligned zero padding between them and at EOF. -/
def xzDecode (input : ByteArray) : Except String ByteArray := do
  let mut out := ByteArray.empty
  let mut pos := 0
  for _ in [:input.size] do
    let (data, stop) ← decodeStream input pos
    out := appendBytes out data
    pos := stop
    for h : i in [stop:input.size] do
      if input[i] != 0 then break
      pos := i + 1
    if pos % wordBytes != 0 then throw "unaligned XZ stream padding"
    if pos == input.size then return out
  throw "missing XZ stream"

namespace Xz

#guard crc64 "123456789".toUTF8 == ByteArray.mk #[0xfa, 0x39, 0x19, 0xdf, 0xbb, 0xc9, 0x5d, 0x99]
#guard (readVli (ByteArray.mk #[0x81, 0x01]) 0).toOption == some (129, 2)
#guard (readVli (ByteArray.mk #[0x80, 0]) 0).toOption.isNone
#guard undoDelta 2 (ByteArray.mk #[1, 2, 3, 255]) == ByteArray.mk #[1, 2, 4, 1]

private def emptyStream := ByteArray.mk #[
  0xfd, 0x37, 0x7a, 0x58, 0x5a, 0, 0, 4, 0xe6, 0xd6, 0xb4, 0x46,
  0, 0, 0, 0, 0x1c, 0xdf, 0x44, 0x21,
  0x1f, 0xb6, 0xf3, 0x7d, 1, 0, 0, 0, 0, 4, 0x59, 0x5a]

#guard (xzEncode ByteArray.empty).toOption == some emptyStream
#guard (xzDecode (emptyStream.push 0)).toOption.isNone
#guard (xzDecode (emptyStream.extract 0 28)).toOption.isNone
#guard (let bytes := ByteArray.mk #[0, 255, 65]
  (xzEncode bytes).toOption.any fun stream =>
    (xzDecode (stream ++ ByteArray.mk #[0, 0, 0, 0] ++ stream)).toOption == some (bytes ++ bytes))

private def repeated := ByteArray.mk (Array.replicate 512 0x61)

#guard (let data := ByteArray.mk #[0, 253, 33, 199, 67, 163, 99, 128, 225]
  encodePackets ByteArray.empty data == (ByteArray.mk #[1, 0, 8] ++ data).push 0)
#guard (xzEncode repeated).toOption.any fun stream =>
  stream[24]? == some 0xe0 && stream.size < repeated.size &&
    (xzDecode stream).toOption == some repeated

-- Exercise both transitions with small packets instead of a large test fixture.
#guard (let input := "ab".toUTF8 ++ repeated ++ "cd".toUTF8
  let first := encodePacket ByteArray.empty input 0 2
  let middle := encodePacket first input 2 repeated.size
  let last := encodePacket middle input (2 + repeated.size) 2
  first[0]? == some 1 && middle[first.size]? == some 0xe0 && last[middle.size]? == some 2 &&
    (lzma2Decode (last.push 0) 0 4096).toOption == some (input, last.size + 1))

/-- Two blocks storing "abc" with both optional sizes. A wrong size in
the index must fail even if the index's own CRC is correct. -/
private def twoBlocks (crcByte unpadded : UInt8) : ByteArray :=
  let header := withCRC (ByteArray.mk #[2, 0xc0, 7, 3, 0x21, 1, 0, 0])
  let block := header ++ ByteArray.mk #[1, 0, 2, 97, 98, 99, 0, 0, crcByte, 0x41, 0x24, 0x35]
  let index := withCRC (ByteArray.mk #[0, 2, 23, 3, unpadded, 3, 0, 0])
  let footer := ByteArray.mk #[2, 0, 0, 0, 0, 1]
  streamHeader .crc32 ++ block ++ block ++ index ++ crc32 footer ++ footer ++ "YZ".toUTF8

#guard (xzDecode (twoBlocks 0xc2 23)).toOption == some "abcabc".toUTF8
#guard (xzDecode (twoBlocks 0xc3 23)).toOption.isNone
#guard (xzDecode (twoBlocks 0xc2 24)).toOption.isNone

end Xz
end Lutils.Compression
