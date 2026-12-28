-- SPDX-License-Identifier: Apache-2.0
import Lutils.Compression.History
import Lutils.Shared.RoundUp
/- Raw DEFLATE streams (RFC 1951). The enclosing format owns the trailer. -/

namespace Lutils.Compression
namespace Deflate

-- RFC 1951 §3.2.3–4. BFINAL and BTYPE precede the optional alignment
-- padding and the pair of complementary LEN and NLEN fields.
def blockHeaderBits : Nat := 3
def storedLengthBytes : Nat := 2
def maxStoredLength : Nat := 0xffff

-- RFC 1951 §3.2.5. The longest match has its own symbol with no extra bits.
def endOfBlock : Nat := 256
def firstLengthCode : Nat := endOfBlock + 1
def maxLengthCode : Nat := 285
def minMatchLength : Nat := 3
def maxMatchLength : Nat := 258
def maxMatchDistance : Nat := 32768

/-- Length codes start at 257 with four symbols per group. Distance
codes start at zero with two. Each index here is relative to that start. -/
structure MatchCodes where
  minimum : Nat
  groupBits : Nat

def lengthCodes : MatchCodes := ⟨minMatchLength, 2⟩
def distanceCodes : MatchCodes := ⟨1, 1⟩

def MatchCodes.groupSize (codes : MatchCodes) : Nat := 2 ^ codes.groupBits

/-- The first two groups encode consecutive values directly. Each later
group doubles the span per symbol, requiring one more bit of offset. -/
@[inline] def MatchCodes.extraBits (codes : MatchCodes) (index : Nat) : Nat :=
  index / codes.groupSize - 1

/-- Remove the group bias from the symbol index before scaling by its
span. An offset of zero selects this first value of the interval. -/
@[inline] def MatchCodes.base (codes : MatchCodes) (index : Nat) : Nat :=
  let extra := codes.extraBits index
  codes.minimum + ((index - codes.groupSize * extra) <<< extra)

/-- Both stored blocks and the trailer start at the first whole byte
after the preceding bits. A byte-aligned boundary needs no padding. -/
def byteAfterBits (pos : Nat) : Nat := ceilDiv pos 8

theorem byteAfterBits_bounds (pos : Nat) :
    pos ≤ byteAfterBits pos * 8 ∧ byteAfterBits pos * 8 < pos + 8 :=
  ceilDiv_bounds pos (by decide : 0 < 8)

-- RFC 1951 §3.2.6 fixed literal and length alphabet.
def firstNineBitLiteral : Nat := 144
def firstEightBitLength : Nat := 280
def fixedDistanceBits : Nat := 5

end Deflate

namespace Inflate
open Deflate

private def maxCodeBits : Nat := 15
private def maxDistanceCode : Nat := 29
-- The fixed tree includes reserved symbols 286 and 287.
private def fixedSymbolCount : Nat := 288

-- The absolute bit offset is the only parser state. Keep the growing byte
-- array separate so that both literals and overlapping matches append in place.
private abbrev Decoder := StateT Nat (Except String)

/-- At most 16 bits are requested at once. Zero padding in this lookahead
never authorizes a read past the input, even on the last partial code. -/
@[inline] private def peek (data : ByteArray) (pos : Nat) : Nat :=
  let base := pos / 8
  let byte (i : Nat) : Nat :=
    if h : base + i < data.size then data[base + i].toNat else 0
  (byte 0 + (byte 1 <<< 8) + (byte 2 <<< 16)) >>> (pos % 8)

@[inline] private def bits (data : ByteArray) (width : Nat) : Decoder Nat := fun pos =>
  if pos + width > data.size * 8 then .error "truncated DEFLATE field"
  else .ok (peek data pos &&& ((1 <<< width) - 1), pos + width)

/-- The symbols at each depth are in canonical order. The number of open
slots doubles with each bit, then decreases by the number of leaves. -/
private abbrev Tree := Array (Array Nat)

private def buildTree (lengths : Array Nat) (requireFull : Bool := false) : Except String Tree := do
  let depth := lengths.foldl max 0
  if depth > maxCodeBits then throw "invalid DEFLATE code length"
  let mut slots := 1
  let mut tree := #[]
  for width in [1:depth + 1] do
    let mut row := #[]
    for h : i in [:lengths.size] do
      if lengths[i] == width then row := row.push i
    if row.size > 2 * slots then throw "oversubscribed DEFLATE tree"
    slots := 2 * slots - row.size
    tree := tree.push row
  -- A one-bit alphabet can have a single leaf. A literal-only block
  -- can omit all distance codes. The code-length tree must be complete.
  if slots != 0 && (requireFull || depth > 1) then throw "incomplete DEFLATE tree"
  return tree

#guard (buildTree #[1, 1, 2]).toOption.isNone
#guard (buildTree #[2, 2]).toOption.isNone
#guard (buildTree #[1] true).toOption.isNone

/-- Huffman codes arrive most significant bit first. After skipping the
leaves at a depth, the residual index identifies a branch at that depth. -/
private def symbol (data : ByteArray) (tree : Tree) : Decoder Nat := fun pos => do
  let word := peek data pos
  let mut index := 0
  for h : i in [:tree.size] do
    index := 2 * index + ((word >>> i) &&& 1)
    let row := tree[i]
    if found : index < row.size then
      if pos + i + 1 > data.size * 8 then throw "truncated DEFLATE code"
      return (row[index], pos + i + 1)
    index := index - row.size
  throw "invalid DEFLATE code"

private def fixedTrees : Except String (Tree × Tree) := do
  let lengths := (Array.range fixedSymbolCount).map fun i =>
    if i < firstNineBitLiteral then 8
    else if i < endOfBlock then 9
    else if i < firstEightBitLength then 7
    else 8
  let distances := Array.replicate (1 <<< fixedDistanceBits) fixedDistanceBits
  return (← buildTree lengths, ← buildTree distances)

-- RFC 1951 §3.2.7. The code-length alphabet adds three repeat symbols.
private abbrev codeLengthCount : Nat := 19
@[match_pattern] private abbrev Repeat.previous : Nat := 16
@[match_pattern] private abbrev Repeat.shortZero : Nat := 17
@[match_pattern] private abbrev Repeat.longZero : Nat := 18

-- Repeats can span the boundary between the two alphabets.
private def readLengths (data : ByteArray) (tree : Tree) (count : Nat) : Decoder (Array Nat) := do
  let mut lengths := #[]
  for _ in [:count] do
    if lengths.size == count then break
    let code ← symbol data tree
    let (width, copies) ← match code with
      | Repeat.previous => do
        let some prev := lengths.back? | throw "missing previous DEFLATE length"
        pure (prev, 3 + (← bits data 2))
      | Repeat.shortZero => do pure (0, 3 + (← bits data 3))
      | Repeat.longZero => do pure (0, 11 + (← bits data 7))
      | n => pure (n, 1)
    if lengths.size + copies > count then throw "too many DEFLATE lengths"
    for _ in [:copies] do lengths := lengths.push width
  return lengths

private def dynamicTrees (data : ByteArray) : Decoder (Tree × Tree) := do
  -- HLIT counts the codes following the mandatory end-of-block symbol.
  let literals := firstLengthCode + (← bits data 5)
  let distances := 1 + (← bits data 5)
  let count := 4 + (← bits data 4)
  if literals > maxLengthCode + 1 then throw "invalid DEFLATE literal count"
  let order : List (Fin codeLengthCount) :=
    [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
  let mut widths : Vector Nat codeLengthCount := Vector.replicate codeLengthCount 0
  for i in order.take count do
    widths := widths.set i.val (← bits data 3) i.isLt
  let codes ← liftM (buildTree widths.toArray true)
  let lengths ← readLengths data codes (literals + distances)
  if lengths.getD endOfBlock 0 == 0 then throw "missing DEFLATE end code"
  let lit ← liftM (buildTree (lengths.extract 0 literals))
  let dist ← liftM (buildTree (lengths.extract literals lengths.size))
  return (lit, dist)

@[inline] private def matchValue (data : ByteArray) (codes : MatchCodes)
    (index : Nat) : Decoder Nat := do
  let extra := codes.extraBits index
  let offset ← if extra == 0 then pure 0 else bits data extra
  return codes.base index + offset

private def matchLength (data : ByteArray) (code : Nat) : Decoder Nat := do
  if code > maxLengthCode then throw "reserved DEFLATE length"
  if code == maxLengthCode then return maxMatchLength
  matchValue data lengthCodes (code - firstLengthCode)

private def matchDistance (data : ByteArray) (code : Nat) : Decoder Nat := do
  if code > maxDistanceCode then throw "reserved DEFLATE distance"
  matchValue data distanceCodes code

-- RFC 1951 §3.2.5 transitions from direct values to one and two extra bits.
#guard ((matchLength .empty 264).run 0).toOption == some (10, 0)
#guard ((matchLength ⟨#[1]⟩ 265).run 0).toOption == some (12, 1)
#guard ((matchLength ⟨#[3]⟩ 269).run 0).toOption == some (22, 2)
#guard ((matchDistance .empty 3).run 0).toOption == some (4, 0)
#guard ((matchDistance ⟨#[1]⟩ 4).run 0).toOption == some (6, 1)
#guard ((matchDistance ⟨#[3]⟩ 6).run 0).toOption == some (12, 2)

-- Check the last valid codes, their extra bit counts and the first reserved codes.
#guard ((matchLength .empty 285).run 0).toOption == some (258, 0)
#guard ((matchLength .empty 286).run 0).toOption.isNone
#guard ((matchDistance ⟨#[0xff, 0x1f]⟩ 29).run 0).toOption == some (32768, 13)
#guard ((matchDistance ⟨#[0xff, 0xff]⟩ 30).run 0).toOption.isNone

private def compressed (data out : ByteArray) (trees : Tree × Tree) : Decoder ByteArray := do
  let mut result := out
  -- Each symbol, including the mandatory end marker, uses at least one bit.
  let remaining := data.size * 8 - (← get)
  for _ in [:remaining] do
    let code ← symbol data trees.1
    if code < endOfBlock then
      result := result.push code.toUInt8
    else if code == endOfBlock then
      return result
    else
      let len ← matchLength data code
      let distance ← matchDistance data (← symbol data trees.2)
      if h : 0 < distance ∧ distance ≤ result.size then
        result := copyMatch distance h.1 len result h.2
      else throw "DEFLATE distance exceeds output"
  throw "missing DEFLATE end code"

private def stored (data out : ByteArray) : Decoder ByteArray := do
  let aligned := byteAfterBits (← get)
  set (8 * aligned)
  let len ← bits data (8 * storedLengthBytes)
  let complement ← bits data (8 * storedLengthBytes)
  if len + complement != maxStoredLength then throw "invalid stored DEFLATE length"
  let start := aligned + 2 * storedLengthBytes
  let stop := start + len
  if stop > data.size then throw "truncated stored DEFLATE block"
  set (8 * stop)
  return data.copySlice start out out.size len false

private def blocks (data : ByteArray) : Decoder ByteArray := do
  let mut out := ByteArray.empty
  -- Even empty blocks consume a header.
  for _ in [:data.size * 8 / blockHeaderBits] do
    let header ← bits data blockHeaderBits
    match header / 2 with
    | 0 => out ← stored data out
    | 1 => out ← compressed data out (← liftM fixedTrees)
    | 2 => out ← compressed data out (← dynamicTrees data)
    | _ => throw "reserved DEFLATE block type"
    if header % 2 == 1 then return out
  throw "truncated DEFLATE stream"

end Inflate

/-- Decode a raw DEFLATE stream at a byte offset. Return the inflated bytes
and the first byte after the final block, leaving any trailer for the caller. -/
def inflate (data : ByteArray) (start : Nat) : Except String (ByteArray × Nat) := do
  let (out, pos) ← (Inflate.blocks data).run (start * 8)
  return (out, Deflate.byteAfterBits pos)

-- A nonzero offset, fixed-code literals, and an unconsumed trailer byte.
#guard (inflate (ByteArray.mk #[0xff, 0xcb, 0x48, 0xcd, 0xc9, 0xc9, 7, 0, 0xff]) 1).toOption ==
  some ("hello".toUTF8, 8)
-- A stored block supplies the history for an overlapping fixed-code match.
#guard (inflate (ByteArray.mk #[0, 2, 0, 0xfd, 0xff, 97, 98, 3, 0x43, 0]) 0).toOption ==
  some ("abababa".toUTF8, 10)
-- Both the length (12) and distance (6) need an extra bit.
#guard (inflate (ByteArray.mk #[0, 6, 0, 0xf9, 0xff, 97, 98, 99, 100, 101, 102,
    0x43, 0x26, 1]) 0).toOption == some ("abcdefabcdefabcdef".toUTF8, 14)

-- Dynamic codes for 'A' and end-of-block, with an empty distance alphabet.
#guard (inflate (ByteArray.mk #[5, 0xc0, 0x81, 8, 0, 0, 0, 0, 0x20, 0xb6, 0xfd, 0xa5, 0x4e]) 0).toOption ==
  some ("A".toUTF8, 13)
#guard (inflate (ByteArray.mk #[3, 0x43, 0]) 0).toOption.isNone
#guard (inflate (ByteArray.mk #[1, 0, 0, 0, 0]) 0).toOption.isNone
#guard (inflate (ByteArray.mk #[5, 0, 0, 0]) 0).toOption.isNone
#guard (inflate (ByteArray.mk #[3]) 0).toOption.isNone
#guard (inflate (ByteArray.mk #[7]) 0).toOption.isNone

end Lutils.Compression
