-- SPDX-License-Identifier: Apache-2.0
/- LZMA specification (2015-06-14), https://www.7-zip.org/sdk.html -/
import Lutils.Compression.LzmaModel

namespace Lutils.Compression
namespace LzmaEncoder
open LzmaModel

-- lc=3, lp=0, pb=2. Use a 4 KiB match window.
-- The all-ones unpacked size tells the decoder to look for the end marker.
private def windowBytes := 4096
private def header : ByteArray :=
  let dict := #[windowBytes.toUInt8, (windowBytes >>> 8).toUInt8,
    (windowBytes >>> 16).toUInt8, (windowBytes >>> 24).toUInt8]
  ByteArray.mk (#[defaultProperties] ++ dict ++ Array.replicate 8 0xff)

private structure Coder where
  low : UInt64 := 0
  width : UInt32 := initialRange.toUInt32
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
  if width < normalizationLimit.toUInt32 then
    Coder.shift { c with low, width := width <<< 8 }
  else { c with low, width }

-- The 11-bit probability of zero stays away from both endpoints, even
-- after arbitrarily many consecutive copies of the same bit.
private abbrev Probability := { p : Nat // 31 ≤ p ∧ p ≤ 2017 }

private def initial : Probability := ⟨initialProbability, by decide⟩

@[inline] private def updateProbability (p : Probability) (one : Bool) : Probability :=
  ⟨adapt p.val one, adapt_bounds p.val one p.property.1 p.property.2⟩

@[inline] private def Coder.bit (c : Coder) (p : Probability) (one : Bool) : Coder :=
  let bound := (c.width >>> probabilityBits.toUInt32) * p.val.toUInt32
  if one then c.select bound (c.width - bound) else c.select 0 bound

-- Model layout for pb=2, lc=3 and lp=0. Reserve the first 2048 counters
-- for match flags, lengths and distances, then eight 768-node literal trees.
private def isRepBase := 48
private def repG0Base := 60
private def shortRepBase := 72
private def lengthBase := 128
private def repLengthBase := 512
private def slotBase := 896
private def suffixBase := 1152
private def alignBase := 1472
private def treeBaseLimit := 1536
private def literalBase := 2048
private def modelSize := 8192

private structure Encoder where
  coder : Coder := {}
  probs : Vector Probability modelSize := Vector.replicate modelSize initial
  state : Fin 12 := 0
  distance : Nat := 1

@[inline] private def Encoder.bit (e : Encoder) (i : Fin modelSize) (one : Bool) : Encoder :=
  let ⟨coder, probs, state, distance⟩ := e
  let p := probs[i]
  ⟨coder.bit p one, probs.set i (updateProbability p one), state, distance⟩

private def matchIndex (s : Fin 12) (pos : Nat) : Fin modelSize :=
  ⟨4 * s.val + pos % 4, by unfold modelSize; omega⟩

private def literalIndex (prev node : UInt8) (context : Fin 3) : Fin modelSize :=
  ⟨literalBase + prev.toNat / 32 * literalTreeSize + context.val * 256 + node.toNat, by
    unfold literalBase literalTreeSize modelSize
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
private def Encoder.tree (e : Encoder) (base : Fin treeBaseLimit) (depth value : Nat)
    (reverse : Bool := false) : Encoder := Id.run do
  let mut enc := e
  let mut node : UInt8 := 1
  for i in [:depth] do
    let shift := if reverse then i else depth - 1 - i
    let bit := (value >>> shift) % 2
    let index : Fin modelSize := ⟨base.val + node.toNat, by
      unfold modelSize
      have hb := base.isLt
      unfold treeBaseLimit at hb
      have := UInt8.toNat_lt node
      omega⟩
    enc := enc.bit index (bit == 1)
    node := (node <<< 1) ||| bit.toUInt8
  return enc

private def lengthFlag (rep : Bool) (offset : Fin 2) : Fin modelSize :=
  ⟨(if rep then repLengthBase else lengthBase) + offset.val, by
    unfold repLengthBase lengthBase modelSize
    split <;> omega⟩

-- Two choice bits, four low trees and four middle trees precede the high tree.
private def midTree := 2 + 4 * 8
private def highTree := midTree + 4 * 8

private def lengthTree (rep : Bool) (offset : Nat) (h : offset ≤ highTree) : Fin treeBaseLimit :=
  ⟨(if rep then repLengthBase else lengthBase) + offset, by
    unfold repLengthBase lengthBase treeBaseLimit
    unfold highTree midTree at h
    split <;> omega⟩

private def Encoder.length (e : Encoder) (pos len : Nat) (rep : Bool) : Encoder :=
  let enc := e.bit (lengthFlag rep 0) (decide (len ≥ middleLength))
  if len < middleLength then
    let low := lengthTree rep (2 + pos % 4 * 8) (by unfold highTree midTree; omega)
    enc.tree low 3 (len - minLength)
  else
    let enc := enc.bit (lengthFlag rep 1) (decide (len ≥ highLength))
    if len < highLength then
      let mid := lengthTree rep (midTree + pos % 4 * 8) (by unfold highTree; omega)
      enc.tree mid 3 (len - middleLength)
    else enc.tree (lengthTree rep highTree (Nat.le_refl _)) 8 (len - highLength)

/-- Direct bits always divide the range in half, without updating a probability. -/
private def Coder.direct (coder : Coder) (value width : Nat) : Coder := Id.run do
  let mut c := coder
  for i in [:width] do
    let half := c.width >>> 1
    let one := (value >>> (width - 1 - i)) % 2 == 1
    c := c.select (if one then half else 0) half
  return c

/-- Each short suffix gets a disjoint tree large enough for the widest
short suffix, at the slot just before direct coding begins. -/
private def suffixTree (slot : Nat) (short : slot < firstDirectSlot) : Fin treeBaseLimit :=
  let stride := 2 ^ suffixBits (firstDirectSlot - 1)
  ⟨suffixBase + stride * (slot - firstSuffixSlot), by
    rw [show stride = 32 by unfold stride; decide]
    unfold suffixBase treeBaseLimit firstSuffixSlot
    unfold firstDirectSlot at short
    omega⟩

private def Encoder.offset (e : Encoder) (len dist : Nat) : Encoder :=
  let slotTree : Fin treeBaseLimit := ⟨slotBase + slotTreeOffset len, by
    unfold slotBase slotTreeOffset treeBaseLimit
    rw [show slotsPerTree = 64 by decide, show distanceContexts = 4 by decide]
    omega⟩
  let slot := distanceSlot dist
  let enc := e.tree slotTree slotBits slot
  if slot < firstSuffixSlot then enc
  else if h : slot < firstDirectSlot then
    enc.tree (suffixTree slot h) (suffixBits slot) dist true
  else
    let coder := enc.coder.direct (dist >>> alignmentBits) (directBits slot)
    let aligned := { enc with coder }
    aligned.tree ⟨alignBase, by decide⟩ alignmentBits dist true

/-- Reuse the previous distance when possible. A new distance also covers
the LZMA-alone end marker, encoded as a length-two match at 2^32. -/
private def Encoder.copy (e : Encoder) (pos len distance : Nat) : Encoder :=
  let s := e.state
  let rep := distance == e.distance
  let enc := e.bit (matchIndex s pos) true
  let enc := enc.bit ⟨isRepBase + s.val, by unfold isRepBase modelSize; omega⟩ rep
  if rep then
    let enc := enc.bit ⟨repG0Base + s.val, by unfold repG0Base modelSize; omega⟩ false
    let enc := enc.bit ⟨shortRepBase + 4 * s.val + pos % 4, by unfold shortRepBase modelSize; omega⟩ true
    let enc := enc.length pos len true
    { enc with state := if s.val < 7 then 8 else 11 }
  else
    let enc := (enc.length pos len false).offset len (distance - 1)
    { enc with distance, state := if s.val < 7 then 7 else 10 }

private def hashBuckets := 8192
private def hashMultiplier := 251

private def hash (a b c : UInt8) : Fin hashBuckets :=
  let pair := a.toNat * hashMultiplier + b.toNat
  ⟨(pair * hashMultiplier + c.toNat) % hashBuckets, Nat.mod_lt _ (by decide)⟩

/-- Compare the actual bytes even on a hash hit. Overlapping copies are
valid because each source byte precedes its corresponding output byte. -/
private def matchLength (data : ByteArray) (src pos : Nat) (before : src < pos) : Nat := Id.run do
  let limit := min maxLength (data.size - pos)
  for h : j in [:limit] do
    have hj : j < min maxLength (data.size - pos) := h.2.1
    if data[src + j]'(by omega) != data[pos + j]'(by omega) then return j
  return limit

private def encode (data : ByteArray) (alone : Bool) : ByteArray := Id.run do
  let out := if alone then header else ByteArray.empty
  let mut enc : Encoder := { coder := { out } }
  -- Remember the latest occurrence of each triple, including those in a copy.
  let mut recent := Vector.replicate hashBuckets data.size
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
    if valid : src < i ∧ i ≤ src + windowBytes then
      let len := matchLength data src i valid.1
      if len ≥ 3 then
        enc := enc.copy i len (i - src)
        next := i + len
        continue
    let prev : UInt8 := if i = 0 then 0 else data[i - 1]'(by omega)
    let prediction := data[i - enc.distance]'(by omega)
    enc := enc.literal i prev prediction byte
  if alone then enc := enc.copy data.size minLength (endDistanceCode + 1)
  let mut c := enc.coder
  -- Flush the cached byte and the four remaining bytes of the low endpoint.
  for _ in [:rangeBytes] do c := c.shift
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
