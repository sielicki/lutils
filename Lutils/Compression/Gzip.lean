-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
import Lutils.Compression.Inflate
import Lutils.Shared.LegacySum
import Lutils.Shared.RoundUp

namespace Lutils.Compression
namespace Gzip

private def invalid := "cannot decompress archive"

-- RFC 1952 §2.3.1. ID1, ID2 and CM precede the flags in every DEFLATE member.
private def deflatePrefix := ByteArray.mk #[0x1f, 0x8b, 8]
-- No flags, timestamp or extra flags, and unknown OS.
private def fixedHeader := deflatePrefix ++ ByteArray.mk #[0, 0, 0, 0, 0, 0, 255]
private def headerCrcFlag : UInt8 := 0x02
private def extraFlag : UInt8 := 0x04
private def nameFlag : UInt8 := 0x08
private def commentFlag : UInt8 := 0x10
private def reservedFlags : UInt8 := 0xe0
private def extraLengthBytes : Nat := 2
private def headerCrcBytes : Nat := 2
private def trailerFieldBytes : Nat := 4
private def trailerBytes : Nat := 2 * trailerFieldBytes  -- CRC32 and ISIZE

private def readLE (data : ByteArray) (start count : Nat) : Except String Nat := do
  let mut n := 0
  for i in [:count] do
    let some b := data[start + i]? | throw invalid
    n := n + (b.toNat <<< (8 * i))
  return n

private def pushLE (out : ByteArray) (n count : Nat) : ByteArray := Id.run do
  let mut out := out
  for i in [:count] do
    out := out.push (n >>> (8 * i)).toUInt8
  return out

private def skipString (data : ByteArray) (start : Nat) : Except String Nat := do
  for h : i in [start:data.size] do
    if data[i] == 0 then return i + 1
  throw invalid

-- The optional CRC covers even the string terminators.
private def payloadStart (data : ByteArray) (start : Nat) : Except String Nat := do
  let flagsPos := start + deflatePrefix.size
  if data.extract start flagsPos != deflatePrefix then throw invalid
  let some flags := data[flagsPos]? | throw invalid
  let mut pos := start + fixedHeader.size
  if flags &&& reservedFlags != 0 || pos > data.size then throw invalid
  if flags &&& extraFlag != 0 then
    let size ← readLE data pos extraLengthBytes
    pos := pos + extraLengthBytes + size
    if pos > data.size then throw invalid
  if flags &&& nameFlag != 0 then pos ← skipString data pos
  if flags &&& commentFlag != 0 then pos ← skipString data pos
  if flags &&& headerCrcFlag != 0 then
    let crc ← readLE data pos headerCrcBytes
    if crc != (LegacySum.crc32b (data.extract start pos)).toUInt16.toNat then throw invalid
    pos := pos + headerCrcBytes
  return pos

private structure Member (start limit : Nat) where
  bytes : ByteArray
  next : Nat
  advances : start < next
  fits : next ≤ limit

/-- Even an empty member consumes compressed input and its complete trailer. -/
private theorem Member.remaining_lt {start limit : Nat} (m : Member start limit) :
    limit - m.next < limit - start := by
  have := m.advances
  have := m.fits
  omega

private def member (data : ByteArray) (start : Nat) : Except String (Member start data.size) := do
  let pos ← payloadStart data start
  let .ok (bytes, stop) := inflate data pos | throw invalid
  if h : start + fixedHeader.size ≤ pos ∧ pos < stop ∧ stop + trailerBytes ≤ data.size then
    let crc ← readLE data stop trailerFieldBytes
    let size ← readLE data (stop + trailerFieldBytes) trailerFieldBytes
    if size != bytes.size.toUInt32.toNat || crc != (LegacySum.crc32b bytes).toNat then throw invalid
    return ⟨bytes, stop + trailerBytes, by omega, h.2.2⟩
  else throw invalid

-- A DEFLATE block mixes little-endian bit fields with MSB-first Huffman codes.
private structure Writer where
  bytes : ByteArray := ByteArray.empty
  pending : Nat := 0
  count : Nat := 0

private def Writer.bits (w : Writer) (value width : Nat) : Writer :=
  let bits := w.pending ||| (value <<< w.count)
  let count := w.count + width
  let full := count / 8
  ⟨pushLE w.bytes bits full, bits >>> (8 * full), count % 8⟩

private def Writer.code (w : Writer) (value width : Nat) : Writer := Id.run do
  let mut reversed := 0
  for i in [:width] do
    reversed := 2 * reversed + ((value >>> i) &&& 1)
  return w.bits reversed width

open Deflate

private def Writer.symbol (w : Writer) (n : Nat) : Writer :=
  if n < firstNineBitLiteral then w.code (0b00110000 + n) 8
  else if n < endOfBlock then w.code (0b110010000 + (n - firstNineBitLiteral)) 9
  else if n < firstEightBitLength then w.code (n - endOfBlock) 7
  else w.code (0b11000000 + (n - firstEightBitLength)) 8

structure Slot where
  index : Nat
  extra : Nat
  offset : Nat

-- In each successive group, each symbol spans twice as many values.
-- Lengths use four symbols per group, distances use two.
private def slot (width value : Nat) : Slot :=
  let extra := value.log2 - width
  let span := 2 ^ extra
  ⟨value / span + 2 ^ width * extra, extra, value % span⟩

/-- The selected symbol and its extra bits recover the exact zero-based value. -/
private theorem slot_roundtrip (width value : Nat) :
    let s := slot width value
    s.offset + 2 ^ s.extra * (s.index - 2 ^ width * s.extra) = value := by
  dsimp only [slot]
  rw [Nat.add_sub_cancel, Nat.mod_add_div]

/-- Once the direct groups are exhausted, the leading bit of the value
accounts for exactly one group after division by the symbol span. -/
private theorem slot_extraBits (width value : Nat) :
    (slot width value).index / 2 ^ width - 1 = (slot width value).extra := by
  dsimp only [slot]
  rw [Nat.add_mul_div_left _ _ (Nat.two_pow_pos width), Nat.div_div_eq_div_mul, ← Nat.pow_add]
  have upper : value / 2 ^ (value.log2 - width + width) < 2 := by
    rw [Nat.div_lt_iff_lt_mul (Nat.two_pow_pos _), Nat.mul_comm, ← Nat.pow_succ]
    exact Nat.lt_of_lt_of_le Nat.lt_log2_self (Nat.pow_le_pow_right (by decide) (by omega))
  by_cases direct : value.log2 ≤ width
  · omega
  have nonzero : value ≠ 0 := by
    intro h
    rw [h, Nat.log2_zero] at direct
    exact direct (Nat.zero_le _)
  have lower : 1 ≤ value / 2 ^ (value.log2 - width + width) := by
    rw [Nat.le_div_iff_mul_le (Nat.two_pow_pos _), Nat.one_mul,
      Nat.sub_add_cancel (by omega : width ≤ value.log2)]
    exact Nat.log2_self_le nonzero
  omega

/-- A grouped match is encoded relative to its smallest value. Length 258
uses a dedicated symbol and bypasses this layout. -/
def matchSlot (codes : MatchCodes) (n : Nat) : Slot :=
  slot codes.groupBits (n - codes.minimum)

/-- The decoder needs only the symbol index to recover the correct bit
count. Adding the transmitted offset to its base recovers the input. -/
theorem matchSlot_exact (codes : MatchCodes) (n : Nat) (h : codes.minimum ≤ n) :
    let s := matchSlot codes n
    codes.extraBits s.index = s.extra ∧ codes.base s.index + s.offset = n := by
  let s := matchSlot codes n
  have width : codes.extraBits s.index = s.extra :=
    slot_extraBits codes.groupBits (n - codes.minimum)
  refine ⟨width, ?_⟩
  change codes.base s.index + s.offset = n
  dsimp only [MatchCodes.base]
  rw [width, Nat.shiftLeft_eq]
  have recover : s.offset + 2 ^ s.extra * (s.index - codes.groupSize * s.extra) =
      n - codes.minimum := slot_roundtrip codes.groupBits (n - codes.minimum)
  rw [Nat.mul_comm _ (2 ^ s.extra), Nat.add_assoc, Nat.add_comm _ s.offset, recover,
    Nat.add_sub_of_le h]

private def Writer.reference (w : Writer) (length distance : Nat) : Writer :=
  let w := if length == maxMatchLength then w.symbol maxLengthCode else
    let s := matchSlot lengthCodes length
    (w.symbol (firstLengthCode + s.index)).bits s.offset s.extra
  let d := matchSlot distanceCodes distance
  (w.code d.index fixedDistanceBits).bits d.offset d.extra

private def matchLength (data : ByteArray) (prev pos : Nat) (earlier : prev < pos) : Nat := Id.run do
  let limit := min maxMatchLength (data.size - pos)
  for h : i in [:limit] do
    have hi := Nat.lt_of_lt_of_le h.upper (Nat.min_le_right maxMatchLength (data.size - pos))
    if data[prev + i]'(by omega) != data[pos + i]'(by omega) then return i
  return limit

private def hashTableSize : Nat := 32768
private def hashMultiplier : Nat := 251
private def finalFixedBlockHeader : Nat := 0b011  -- BTYPE=01, BFINAL=1

-- Keep only the latest candidate per three-byte hash. Verify the bytes
-- before emitting a match, including overlaps such as a repeated byte.
private def fixedBlock (data : ByteArray) : ByteArray := Id.run do
  let mut w := ({} : Writer).bits finalFixedBlockHeader blockHeaderBits
  let mut table : Vector Nat hashTableSize := Vector.replicate hashTableSize data.size
  let mut next := 0
  for h : i in [:data.size] do
    let byte := data[i].toNat
    let mut prev := data.size
    if room : i + 2 < data.size then
      let pair := hashMultiplier * byte + (data[i + 1]'(by omega)).toNat
      let key := (hashMultiplier * pair + data[i + 2].toNat) % hashTableSize
      have hk : key < hashTableSize := Nat.mod_lt _ (by decide)
      prev := table[key]
      table := table.set key i hk
    if i < next then continue
    let len := if valid : prev < i ∧ i - prev ≤ maxMatchDistance then
      matchLength data prev i valid.1 else 0
    if len < minMatchLength then
      w := w.symbol byte
    else
      w := w.reference len (i - prev)
      next := i + len
  w := w.symbol endOfBlock
  return if w.count == 0 then w.bytes else w.bytes.push w.pending.toUInt8

-- RFC 1951 §3.2.4. A padded header byte precedes LEN and its complement NLEN.
private def storedHeaderBytes : Nat := 1 + 2 * storedLengthBytes

private def storedBlocks (data : ByteArray) (blocks : Nat) : ByteArray := Id.run do
  let mut out := ByteArray.emptyWithCapacity (data.size + storedHeaderBytes * blocks)
  for i in [:blocks] do
    let start := i * maxStoredLength
    let size := min maxStoredLength (data.size - start)
    out := out.push (if i + 1 == blocks then 1 else 0)
    out := pushLE out size storedLengthBytes
    out := pushLE out (maxStoredLength - size) storedLengthBytes
    out := data.copySlice start out out.size size false
  return out

private def deflate (data : ByteArray) : ByteArray :=
  let fixed := fixedBlock data
  let blocks := max 1 (ceilDiv data.size maxStoredLength)
  if fixed.size > data.size + storedHeaderBytes * blocks then storedBlocks data blocks else fixed

end Gzip

open Gzip

/-- Encode a single gzip member without recording a timestamp or filename. -/
def gzipEncode (data : ByteArray) : Except String ByteArray :=
  let out := fixedHeader ++ deflate data
  let out := pushLE out (LegacySum.crc32b data).toNat trailerFieldBytes
  .ok (pushLE out data.size trailerFieldBytes)

/-- Verify each concatenated member independently, decoding exactly one layer. -/
def gzipDecode (data : ByteArray) : Except String ByteArray :=
  go 0 .empty
where
  go (pos : Nat) (out : ByteArray) : Except String ByteArray := do
    let m ← member data pos
    let out := if out.isEmpty then m.bytes else out.fastAppend m.bytes
    if m.next == data.size then return out
    go m.next out
  termination_by data.size - pos
  decreasing_by exact m.remaining_lt

namespace Gzip

private def hello := ByteArray.mk #[
  0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 255, 0xcb, 0x48, 0xcd, 0xc9, 0xc9, 7, 0,
  0x86, 0xa6, 0x10, 0x36, 5, 0, 0, 0]

#guard gzipEncode "hello".toUTF8 = .ok hello
#guard gzipDecode (hello ++ hello) = .ok "hellohello".toUTF8
#guard (gzipDecode (hello ++ hello.extract 0 (hello.size - 1))).toOption.isNone
#guard (gzipDecode .empty).toOption.isNone
#guard (gzipEncode hello >>= gzipDecode) = .ok hello
#guard (gzipDecode (hello.push 0)).toOption.isNone
#guard (gzipDecode (hello.extract 0 (hello.size - 1))).toOption.isNone
#guard (gzipDecode ((hello.extract 0 17) ++ ByteArray.mk #[0, 0, 0, 0, 5, 0, 0, 0])).toOption.isNone
#guard (gzipDecode ((hello.extract 0 21) ++ ByteArray.mk #[0, 0, 0, 0])).toOption.isNone

-- Extra field, filename and comment with a header checksum.
private def optionalHeader := ByteArray.mk #[
  0x1f, 0x8b, 8, 30, 0, 0, 0, 0, 0, 255, 4, 0, 65, 66, 0, 0, 120, 0, 121, 0]

#guard gzipDecode (pushLE optionalHeader (LegacySum.crc32b optionalHeader).toNat 2 ++
  hello.extract 10 hello.size) = .ok "hello".toUTF8
#guard (gzipDecode (pushLE optionalHeader ((LegacySum.crc32b optionalHeader).toNat + 1) 2 ++
  hello.extract 10 hello.size)).toOption.isNone

#guard (gzipEncode ByteArray.empty >>= gzipDecode) = .ok ByteArray.empty
#guard
  let data := ByteArray.mk (Array.replicate 600 65)
  match gzipEncode data with
  | .ok encoded => encoded.size < 40 && (gzipDecode encoded).toOption == some data
  | _ => false
#guard
  let data := ByteArray.mk ((Array.range 256).map UInt8.ofNat)
  (gzipEncode (data ++ data) >>= gzipDecode).toOption == some (data ++ data)
#guard
  let data := ByteArray.mk ((Array.range 64).map fun n => (160 + n).toUInt8)
  let raw := deflate data
  raw[0]? == some 1 && (inflate raw 0).toOption == some (data, raw.size)

end Gzip
end Lutils.Compression
