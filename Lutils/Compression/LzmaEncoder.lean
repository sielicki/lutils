-- SPDX-License-Identifier: Apache-2.0
/- LZMA specification (2015-06-14), https://www.7-zip.org/sdk.html -/
namespace Lutils.Compression
namespace LzmaEncoder

-- lc=3, lp=0, pb=2. Literals need only the minimum 4 KiB dictionary.
-- The all-ones unpacked size tells the decoder to look for the end marker.
private def header := ByteArray.mk #[
  0x5d, 0, 0x10, 0, 0, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff]

private structure Coder where
  low : UInt64 := 0
  width : UInt32 := 0xffffffff
  cached : UInt8 := 0
  pending : Nat := 0
  out : ByteArray := header

/-- Delay a run of 0xff until the carry into the preceding byte is known. -/
private def Coder.shift (c : Coder) : Coder := Id.run do
  let ⟨low, width, cached, pending, out⟩ := c
  let carry := (low >>> 32).toUInt8
  let high := (low >>> 24).toUInt8
  let next := (low.toUInt32 <<< 8).toUInt64
  if high == 0xff && carry == 0 then
    return ⟨next, width, cached, pending + 1, out⟩
  let mut bytes := out.push (cached + carry)
  for _ in [0:pending] do bytes := bytes.push (0xff + carry)
  return ⟨next, width, high, 0, bytes⟩

@[inline] private def Coder.select (c : Coder) (offset width : UInt32) : Coder :=
  let low := c.low + offset.toUInt64
  if width < 0x01000000 then
    Coder.shift { c with low, width := width <<< 8 }
  else { c with low, width }

-- The 11-bit probability of zero stays away from both endpoints, even
-- after arbitrarily many consecutive copies of the same bit.
private abbrev Probability := { p : Nat // 31 ≤ p ∧ p ≤ 2017 }

private def initial : Probability := ⟨1024, by decide⟩

@[inline] private def adapt (p : Probability) (one : Bool) : Probability :=
  ⟨if one then p.val - p.val / 32 else p.val + (2048 - p.val) / 32, by
    have := p.property
    split <;> omega⟩

@[inline] private def Coder.bit (c : Coder) (p : Probability) (one : Bool) : Coder :=
  let bound := (c.width >>> 11) * p.val.toUInt32
  if one then c.select bound (c.width - bound) else c.select 0 bound

-- Literals leave the LZMA state at zero. Keep four position counters for
-- IsMatch and eight literal trees selected by the previous byte's high bits.
private structure Encoder where
  coder : Coder := {}
  probs : Vector Probability 2052 := Vector.replicate 2052 initial

@[inline] private def Encoder.bit (e : Encoder) (i : Fin 2052) (one : Bool) : Encoder :=
  let p := e.probs[i]
  ⟨e.coder.bit p one, e.probs.set i (adapt p one)⟩

private def position (pos : Nat) : Fin 2052 := ⟨pos % 4, by omega⟩

private def literalIndex (prev node : UInt8) : Fin 2052 :=
  ⟨4 + prev.toNat / 32 * 256 + node.toNat, by
    have hp := UInt8.toNat_lt prev
    have hn := UInt8.toNat_lt node
    omega⟩

private def Encoder.literal (e : Encoder) (pos : Nat) (prev byte : UInt8) : Encoder := Id.run do
  let mut enc := e.bit (position pos) false
  let mut node : UInt8 := 1
  for j in [0:8] do
    let bit := (byte >>> (7 - j).toUInt8) &&& 1
    enc := enc.bit (literalIndex prev node) (bit == 1)
    node := (node <<< 1) ||| bit
  return enc

/-- The first and only match is the end marker, length 2 and zero-based
distance 0xffffffff. All its models after IsMatch are still at one half. -/
private def Encoder.finish (e : Encoder) (size : Nat) : ByteArray := Id.run do
  let mut c := e.coder.bit e.probs[position size] true
  -- IsRep, length choice, and the three low length bits are all zero.
  for _ in [0:5] do c := c.bit initial false
  -- Slot 63, then 26 direct bits and the four alignment bits, all ones.
  for _ in [0:6] do c := c.bit initial true
  for _ in [0:26] do
    let half := c.width >>> 1
    c := c.select half half
  for _ in [0:4] do c := c.bit initial true
  -- Flush the cached byte and the four remaining bytes of the low endpoint.
  for _ in [0:5] do c := c.shift
  return c.out

-- A carry turns every deferred 0xff into zero.
#guard (Coder.shift { low := 0x100000000, cached := 12, pending := 2, out := ByteArray.empty }).out ==
  ByteArray.mk #[13, 0, 0]

end LzmaEncoder

/-- Encode an LZMA-alone stream using adaptive literals and an end marker. -/
def lzmaEncode (data : ByteArray) : Except String ByteArray := do
  let mut encoder : LzmaEncoder.Encoder := {}
  let mut prev : UInt8 := 0
  for h : i in [0:data.size] do
    let byte := data[i]
    encoder := encoder.literal i prev byte
    prev := byte
  return encoder.finish data.size

#guard (lzmaEncode ByteArray.empty).toOption == some (ByteArray.mk #[
  0x5d, 0, 0x10, 0, 0, 255, 255, 255, 255, 255, 255, 255, 255,
  0, 0x83, 0xff, 0xfb, 0xff, 0xff, 0xc0, 0, 0, 0])
#guard (lzmaEncode "a".toUTF8).toOption == some (ByteArray.mk #[
  0x5d, 0, 0x10, 0, 0, 255, 255, 255, 255, 255, 255, 255, 255,
  0, 0x30, 0xc1, 0xfb, 0xff, 0xff, 0xff, 0xe0, 0, 0, 0])

end Lutils.Compression
