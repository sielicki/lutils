-- SPDX-License-Identifier: Apache-2.0
/- LZMA specification (2015-06-14), https://www.7-zip.org/sdk.html -/
namespace Lutils.Compression
namespace LzmaEncoder

-- lc=3, lp=0, pb=2. Use a 4 KiB match window.
-- The all-ones unpacked size tells the decoder to look for the end marker.
private def header := ByteArray.mk #[
  0x5d, 0, 0x10, 0, 0, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff]

private structure Coder where
  low : UInt64 := 0
  width : UInt32 := 0xffffffff
  cached : UInt8 := 0
  pending : Nat := 0
  out : ByteArray := ByteArray.empty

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

-- Model layout for pb=2, lc=3 and lp=0. Reserve the first 2048 counters
-- for match flags, lengths and distances, then eight 768-node literal trees.
private structure Encoder where
  coder : Coder := {}
  probs : Vector Probability 8192 := Vector.replicate 8192 initial
  state : Fin 12 := 0
  distance : Nat := 1

@[inline] private def Encoder.bit (e : Encoder) (i : Fin 8192) (one : Bool) : Encoder :=
  let ⟨coder, probs, state, distance⟩ := e
  let p := probs[i]
  ⟨coder.bit p one, probs.set i (adapt p one), state, distance⟩

private def matchIndex (s : Fin 12) (pos : Nat) : Fin 8192 :=
  ⟨4 * s.val + pos % 4, by omega⟩

private def literalIndex (prev node : UInt8) (context : Fin 3) : Fin 8192 :=
  ⟨2048 + prev.toNat / 32 * 768 + context.val * 256 + node.toNat, by
    have hp := UInt8.toNat_lt prev
    have hn := UInt8.toNat_lt node
    omega⟩

private def afterLiteral (s : Fin 12) : Fin 12 :=
  ⟨if s.val < 4 then 0 else if s.val < 10 then s.val - 3 else s.val - 6, by
    split
    · decide
    · split <;> omega⟩

/-- After a match, use the byte at the last distance to predict the next
literal until its first differing bit. -/
private def Encoder.literal (e : Encoder) (pos : Nat) (prev prediction byte : UInt8) :
    Encoder := Id.run do
  let s := e.state
  let mut enc := e.bit (matchIndex s pos) false
  let mut matched := decide (s.val ≥ 7)
  let mut node : UInt8 := 1
  for j in [:8] do
    let bit := (byte >>> (7 - j).toUInt8) &&& 1
    let expected := (prediction >>> (7 - j).toUInt8) &&& 1
    let context : Fin 3 := if !matched then 0 else if expected == 0 then 1 else 2
    enc := enc.bit (literalIndex prev node context) (bit == 1)
    if expected != bit then matched := false
    node := (node <<< 1) ||| bit
  return { enc with state := afterLiteral s }

-- Trees are at most eight bits deep. Only distance suffixes and the
-- alignment field visit the least significant bit first.
private def Encoder.tree (e : Encoder) (base : Fin 1536) (depth value : Nat)
    (reverse : Bool := false) : Encoder := Id.run do
  let mut enc := e
  let mut node : UInt8 := 1
  for i in [:depth] do
    let shift := if reverse then i else depth - 1 - i
    let bit := (value >>> shift) % 2
    let index : Fin 8192 := ⟨base.val + node.toNat, by
      have := UInt8.toNat_lt node
      omega⟩
    enc := enc.bit index (bit == 1)
    node := (node <<< 1) ||| bit.toUInt8
  return enc

private def Encoder.length (e : Encoder) (pos len : Nat) (rep : Bool) : Encoder :=
  let base := if rep then 512 else 128
  have hb : base ≤ 512 := by unfold base; split <;> decide
  let enc := e.bit ⟨base, by omega⟩ (decide (len ≥ 10))
  if len < 10 then enc.tree ⟨base + 2 + pos % 4 * 8, by omega⟩ 3 (len - 2)
  else
    let enc := enc.bit ⟨base + 1, by omega⟩ (decide (len ≥ 18))
    if len < 18 then enc.tree ⟨base + 34 + pos % 4 * 8, by omega⟩ 3 (len - 10)
    else enc.tree ⟨base + 66, by omega⟩ 8 (len - 18)

/-- The slot encodes the leading two bits of a zero-based distance.
Longer distances leave only the lowest four bits probability-coded. -/
private def Encoder.offset (e : Encoder) (len dist : Nat) : Encoder := Id.run do
  let slotBase : Fin 1536 := ⟨896 + 64 * min 3 (len - 2), by omega⟩
  if dist < 4 then return e.tree slotBase 6 dist
  let count := dist.log2 - 1
  let slot := 2 * (count + 1) + (dist >>> count) % 2
  let enc := e.tree slotBase 6 slot
  if h : slot < 14 then
    return enc.tree ⟨1152 + 32 * (slot - 4), by omega⟩ count dist true
  let ⟨coder, probs, state, distance⟩ := enc
  let mut c := coder
  for i in [:(count - 4)] do
    let half := c.width >>> 1
    let one := (dist >>> (count - 1 - i)) % 2 == 1
    c := c.select (if one then half else 0) half
  let enc : Encoder := ⟨c, probs, state, distance⟩
  return enc.tree 1472 4 dist true

/-- Reuse the previous distance when possible. A new distance also covers
the LZMA-alone end marker, encoded as a length-two match at 2^32. -/
private def Encoder.copy (e : Encoder) (pos len distance : Nat) : Encoder :=
  let s := e.state
  let rep := distance == e.distance
  let enc := e.bit (matchIndex s pos) true
  let enc := enc.bit ⟨48 + s.val, by omega⟩ rep
  if rep then
    let enc := enc.bit ⟨60 + s.val, by omega⟩ false
    let enc := enc.bit ⟨72 + 4 * s.val + pos % 4, by omega⟩ true
    let enc := enc.length pos len true
    { enc with state := if s.val < 7 then 8 else 11 }
  else
    let enc := (enc.length pos len false).offset len (distance - 1)
    { enc with distance, state := if s.val < 7 then 7 else 10 }

private def hash (a b c : UInt8) : Fin 8192 :=
  ⟨((a.toNat * 251 + b.toNat) * 251 + c.toNat) % 8192, Nat.mod_lt _ (by decide)⟩

/-- Compare the actual bytes even on a hash hit. Overlapping copies are
valid because each source byte precedes its corresponding output byte. -/
private def matchLength (data : ByteArray) (src pos : Nat) (before : src < pos) : Nat := Id.run do
  let limit := min 273 (data.size - pos)
  for h : j in [:limit] do
    have hj : j < min 273 (data.size - pos) := h.2.1
    if data[src + j]'(by omega) != data[pos + j]'(by omega) then return j
  return limit

private def encode (data : ByteArray) (alone : Bool) : ByteArray := Id.run do
  let out := if alone then header else ByteArray.empty
  let mut enc : Encoder := { coder := { out } }
  -- Remember the latest occurrence of each triple, including those in a copy.
  let mut recent := Vector.replicate 8192 data.size
  let mut next := 0
  for h : i in [:data.size] do
    have hi : i < data.size := h.2.1
    let byte := data[i]
    let mut src := data.size
    if h3 : i + 2 < data.size then
      let key := hash byte (data[i + 1]'(by omega)) data[i + 2]
      src := recent[key]
      recent := recent.set key i
    if i < next then continue
    if valid : src < i ∧ i ≤ src + 4096 then
      let len := matchLength data src i valid.1
      if len ≥ 3 then
        enc := enc.copy i len (i - src)
        next := i + len
        continue
    let prev : UInt8 := if i = 0 then 0 else data[i - 1]'(by omega)
    let prediction := data[i - enc.distance]'(by omega)
    enc := enc.literal i prev prediction byte
  if alone then enc := enc.copy data.size 2 0x100000000
  let mut c := enc.coder
  -- Flush the cached byte and the four remaining bytes of the low endpoint.
  for _ in [:5] do c := c.shift
  return c.out

-- A carry turns every deferred 0xff into zero.
#guard (Coder.shift { low := 0x100000000, cached := 12, pending := 2, out := ByteArray.empty }).out ==
  ByteArray.mk #[13, 0, 0]

end LzmaEncoder

/-- A raw LZMA2 payload with fresh models and dictionary, properties 0x5d.
The caller supplies the chunk header and size, so there is no end marker. -/
def lzmaEncodeChunk (data : ByteArray) : ByteArray :=
  LzmaEncoder.encode data false

/-- Encode an LZMA-alone stream with an explicit end marker. -/
def lzmaEncode (data : ByteArray) : Except String ByteArray :=
  .ok (LzmaEncoder.encode data true)

-- One literal followed by a four-byte overlapping repeat at distance one.
#guard lzmaEncodeChunk (ByteArray.mk #[0, 0, 0, 0, 0]) ==
  ByteArray.mk #[0, 0, 0x68, 0xfe, 0x5c, 0, 0]
#guard (lzmaEncodeChunk (ByteArray.mk (Array.replicate 1024 65))).size < 20

#guard (lzmaEncode ByteArray.empty).toOption == some (ByteArray.mk #[
  0x5d, 0, 0x10, 0, 0, 255, 255, 255, 255, 255, 255, 255, 255,
  0, 0x83, 0xff, 0xfb, 0xff, 0xff, 0xc0, 0, 0, 0])
#guard (lzmaEncode "a".toUTF8).toOption == some (ByteArray.mk #[
  0x5d, 0, 0x10, 0, 0, 255, 255, 255, 255, 255, 255, 255, 255,
  0, 0x30, 0xc1, 0xfb, 0xff, 0xff, 0xff, 0xe0, 0, 0, 0])

end Lutils.Compression
