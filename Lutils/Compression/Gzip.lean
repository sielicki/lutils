-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
import Lutils.Compression.Inflate
import Lutils.Shared.LegacySum
import Lutils.Shared.RoundUp

namespace Lutils.Compression
namespace Gzip

private def invalid := "cannot decompress archive"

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

-- RFC 1952 §2.3.1. The optional CRC covers even the string terminators.
private def payloadStart (data : ByteArray) (start : Nat) : Except String Nat := do
  let [0x1f, 0x8b, 8, flags] := (data.extract start (start + 4)).toList | throw invalid
  let mut pos := start + 10
  if flags >= 32 || pos > data.size then throw invalid
  if flags &&& 4 != 0 then
    let size ← readLE data pos 2
    pos := pos + 2 + size
    if pos > data.size then throw invalid
  if flags &&& 8 != 0 then pos ← skipString data pos
  if flags &&& 16 != 0 then pos ← skipString data pos
  if flags &&& 2 != 0 then
    let crc ← readLE data pos 2
    if crc != (LegacySum.crc32b (data.extract start pos)).toNat % 65536 then throw invalid
    pos := pos + 2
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
  if h : start + 10 ≤ pos ∧ pos < stop ∧ stop + 8 ≤ data.size then
    let crc ← readLE data stop 4
    let size ← readLE data (stop + 4) 4
    if size != bytes.size.toUInt32.toNat || crc != (LegacySum.crc32b bytes).toNat then throw invalid
    return ⟨bytes, stop + 8, by omega, h.2.2⟩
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

-- RFC 1951 §3.2.6 fixed literal and length alphabet.
private def Writer.symbol (w : Writer) (n : Nat) : Writer :=
  if n < 144 then w.code (48 + n) 8
  else if n < 256 then w.code (400 + (n - 144)) 9
  else if n < 280 then w.code (n - 256) 7
  else w.code (192 + (n - 280)) 8

private structure Slot where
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

private def Writer.reference (w : Writer) (length distance : Nat) : Writer :=
  let w := if length == 258 then w.symbol 285 else
    let s := slot 2 (length - 3)
    (w.symbol (257 + s.index)).bits s.offset s.extra
  let d := slot 1 (distance - 1)
  (w.code d.index 5).bits d.offset d.extra

private def matchLength (data : ByteArray) (prev pos : Nat) (earlier : prev < pos) : Nat := Id.run do
  let limit := min 258 (data.size - pos)
  for h : i in [:limit] do
    have hi := Nat.lt_of_lt_of_le h.upper (Nat.min_le_right 258 (data.size - pos))
    if data[prev + i]'(by omega) != data[pos + i]'(by omega) then return i
  return limit

-- Keep only the latest candidate per three-byte hash. Verify the bytes
-- before emitting a match, including overlaps such as a repeated byte.
private def fixedBlock (data : ByteArray) : ByteArray := Id.run do
  let mut w := ({} : Writer).bits 3 3
  let mut table : Vector Nat 32768 := Vector.replicate 32768 data.size
  let mut next := 0
  for h : i in [:data.size] do
    let byte := data[i].toNat
    let mut prev := data.size
    if room : i + 2 < data.size then
      let pair := 251 * byte + (data[i + 1]'(by omega)).toNat
      let key := (251 * pair + data[i + 2].toNat) % 32768
      have hk : key < 32768 := Nat.mod_lt _ (by decide)
      prev := table[key]
      table := table.set key i hk
    if i < next then continue
    let len := if valid : prev < i ∧ i - prev ≤ 32768 then matchLength data prev i valid.1 else 0
    if len < 3 then
      w := w.symbol byte
    else
      w := w.reference len (i - prev)
      next := i + len
  w := w.symbol 256
  return if w.count == 0 then w.bytes else w.bytes.push w.pending.toUInt8

private def storedBlocks (data : ByteArray) (blocks : Nat) : ByteArray := Id.run do
  let mut out := ByteArray.emptyWithCapacity (data.size + 5 * blocks)
  for i in [:blocks] do
    let start := i * 65535
    let size := min 65535 (data.size - start)
    out := out.push (if i + 1 == blocks then 1 else 0)
    out := pushLE (pushLE out size 2) (65535 - size) 2
    out := data.copySlice start out out.size size false
  return out

private def deflate (data : ByteArray) : ByteArray :=
  let fixed := fixedBlock data
  let blocks := max 1 (ceilDiv data.size 65535)
  if fixed.size > data.size + 5 * blocks then storedBlocks data blocks else fixed

end Gzip

open Gzip

/-- Encode a single gzip member without recording a timestamp or filename. -/
def gzipEncode (data : ByteArray) : Except String ByteArray :=
  let hdr := ByteArray.mk #[0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 255]
  let out := hdr ++ deflate data
  .ok (pushLE (pushLE out (LegacySum.crc32b data).toNat 4) data.size 4)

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
