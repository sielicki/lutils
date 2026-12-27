-- SPDX-License-Identifier: Apache-2.0
/- Raw DEFLATE streams (RFC 1951). The enclosing format owns the trailer. -/

namespace Lutils.Compression
namespace Inflate

-- The absolute bit offset is the only parser state. Keep the growing byte
-- array separate so that both literals and overlapping matches append in place.
private abbrev Decoder := StateT Nat (Except String)

/-- At most 16 bits are requested at once. Zero padding in this lookahead
never authorizes a read past the input, even on the last partial code. -/
@[inline] private def peek (data : ByteArray) (pos : Nat) : Nat :=
  let base := pos / 8
  let byte (i : Nat) : Nat :=
    if h : base + i < data.size then data[base + i].toNat else 0
  (byte 0 + 256 * byte 1 + 65536 * byte 2) >>> (pos % 8)

@[inline] private def bits (data : ByteArray) (width : Nat) : Decoder Nat := fun pos =>
  if pos + width > data.size * 8 then .error "truncated DEFLATE field"
  else .ok (peek data pos &&& ((1 <<< width) - 1), pos + width)

/-- The symbols at each depth are in canonical order. The number of open
slots doubles with each bit, then decreases by the number of leaves. -/
private abbrev Tree := Array (Array Nat)

private def buildTree (lengths : Array Nat) (requireFull : Bool := false) : Except String Tree := do
  let depth := lengths.foldl max 0
  if depth > 15 then throw "invalid DEFLATE code length"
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
  let lengths := (Array.range 288).map fun i =>
    if i < 144 then 8 else if i < 256 then 9 else if i < 280 then 7 else 8
  return (← buildTree lengths, ← buildTree (Array.replicate 32 5))

-- Repeats can span the boundary between the two alphabets.
private def readLengths (data : ByteArray) (tree : Tree) (count : Nat) : Decoder (Array Nat) := do
  let mut lengths := #[]
  for _ in [:count] do
    if lengths.size == count then break
    let code ← symbol data tree
    let (width, copies) ← match code with
      | 16 => do
        let some prev := lengths.back? | throw "missing previous DEFLATE length"
        pure (prev, 3 + (← bits data 2))
      | 17 => do pure (0, 3 + (← bits data 3))
      | 18 => do pure (0, 11 + (← bits data 7))
      | n => pure (n, 1)
    if lengths.size + copies > count then throw "too many DEFLATE lengths"
    for _ in [:copies] do lengths := lengths.push width
  return lengths

private def dynamicTrees (data : ByteArray) : Decoder (Tree × Tree) := do
  let literals := 257 + (← bits data 5)
  let distances := 1 + (← bits data 5)
  let count := 4 + (← bits data 4)
  if literals > 286 then throw "invalid DEFLATE literal count"
  let order : List (Fin 19) :=
    [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
  let mut widths : Vector Nat 19 := Vector.replicate 19 0
  for i in order.take count do
    widths := widths.set i.val (← bits data 3) i.isLt
  let codes ← liftM (buildTree widths.toArray true)
  let lengths ← readLengths data codes (literals + distances)
  if lengths.getD 256 0 == 0 then throw "missing DEFLATE end code"
  let lit ← liftM (buildTree (lengths.extract 0 literals))
  let dist ← liftM (buildTree (lengths.extract literals lengths.size))
  return (lit, dist)

-- In each group, the number of extra bits increases by one and the
-- interval for each symbol doubles. Code 285 is the special maximum.
private def matchLength (data : ByteArray) (code : Nat) : Decoder Nat := do
  if code > 285 then throw "reserved DEFLATE length"
  if code == 285 then return 258
  let i := code - 257
  if i < 8 then return i + 3
  let extra := i / 4 - 1
  return 3 + ((4 + i % 4) <<< extra) + (← bits data extra)

private def matchDistance (data : ByteArray) (code : Nat) : Decoder Nat := do
  if code > 29 then throw "reserved DEFLATE distance"
  if code < 4 then return code + 1
  let extra := code / 2 - 1
  return 1 + ((2 + code % 2) <<< extra) + (← bits data extra)

/-- Recompute the source index after every push so a match can copy itself. -/
private def copyMatch (distance : Nat) (positive : 0 < distance) :
    Nat → (out : ByteArray) → distance ≤ out.size → ByteArray
  | 0, out, _ => out
  | n + 1, out, valid =>
    let byte := out[out.size - distance]'(by omega)
    copyMatch distance positive n (out.push byte) (by rw [ByteArray.size_push]; omega)

private theorem copyMatch_size (distance : Nat) (positive : 0 < distance)
    (n : Nat) (out : ByteArray) (valid : distance ≤ out.size) :
    (copyMatch distance positive n out valid).size = out.size + n := by
  induction n generalizing out with
  | zero => rfl
  | succ n ih =>
    rw [copyMatch, ih, ByteArray.size_push]
    omega

private def compressed (data out : ByteArray) (trees : Tree × Tree) : Decoder ByteArray := do
  let mut result := out
  -- Each symbol, including the mandatory end marker, uses at least one bit.
  let remaining := data.size * 8 - (← get)
  for _ in [:remaining] do
    let code ← symbol data trees.1
    if code < 256 then
      result := result.push code.toUInt8
    else if code == 256 then
      return result
    else
      let len ← matchLength data code
      let distance ← matchDistance data (← symbol data trees.2)
      if h : 0 < distance ∧ distance ≤ result.size then
        result := copyMatch distance h.1 len result h.2
      else throw "DEFLATE distance exceeds output"
  throw "missing DEFLATE end code"

private def stored (data out : ByteArray) : Decoder ByteArray := do
  let aligned := ((← get) + 7) / 8
  set (8 * aligned)
  let len ← bits data 16
  let complement ← bits data 16
  if len + complement != 65535 then throw "invalid stored DEFLATE length"
  let stop := aligned + 4 + len
  if stop > data.size then throw "truncated stored DEFLATE block"
  set (8 * stop)
  return data.copySlice (aligned + 4) out out.size len false

private def blocks (data : ByteArray) : Decoder ByteArray := do
  let mut out := ByteArray.empty
  -- At least three bits per block, even when it produces no bytes.
  for _ in [:data.size * 8 / 3] do
    let header ← bits data 3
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
  return (out, (pos + 7) / 8)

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
