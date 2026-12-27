-- SPDX-License-Identifier: Apache-2.0
/- Zstandard literals sections and Huffman decoding (RFC 8878 §§3.1.1.3.1 and 4.2). -/
import Lutils.Compression.Zstd.FSE

namespace Lutils.Compression.Zstd

/-- A prefix indexes the symbol and the number of bits it consumes. -/
structure Huffman where
  depth : Fin 12
  table : Array (UInt8 × Nat)

/-- The unlisted final symbol fills the gap to the next power of two. -/
private def buildHuffman (weights : Array Nat) : Except String Huffman := do
  if weights.size > 255 then throw "too many Huffman weights"
  let mut total := 0
  for w in weights do
    if w > 11 then throw "invalid Huffman weight"
    if w > 0 then total := total + (1 <<< (w - 1))
  if total == 0 then throw "empty Huffman tree"
  let bits := total.log2 + 1
  let depth : Fin 12 ←
    if h : bits < 12 then pure ⟨bits, h⟩ else throw "Huffman tree too deep"
  let missing := (1 <<< bits) - total
  if (1 <<< missing.log2) != missing then throw "invalid final Huffman weight"
  let all := weights.push (missing.log2 + 1)
  unless all.contains 1 do throw "missing longest Huffman codes"
  -- Enumerate longest codes first, breaking ties by byte value. A short code
  -- matches every suffix of its unused low bits in the lookup table.
  let mut table : Array (UInt8 × Nat) := #[]
  for w in [1:bits + 1] do
    for h : i in [:all.size] do
      if all[i]'h.2.1 == w then
        let entry := (i.toUInt8, bits + 1 - w)
        for _ in [:(1 <<< (w - 1))] do
          table := table.push entry
  return { depth, table }

private def readHuffman (block : ByteArray) (start stop : Nat) :
    Except String (Huffman × Nat) := do
  if start ≥ stop then throw "missing Huffman tree"
  let header ← readLE block start 1
  let count := header - 127
  let body := start + 1
  let next := body + (if header < 128 then header else (count + 1) / 2)
  if next > stop then throw "truncated Huffman tree"
  let weights ← if header < 128 then decodeWeights (block.extract body next) else do
    let mut direct : Array Nat := #[]
    for i in [:count] do
      let pair ← readLE block (body + i / 2) 1
      direct := direct.push (if i % 2 == 0 then pair / 16 else pair % 16)
    pure direct
  return (← buildHuffman weights, next)

/-- Read toward the beginning of this stream. Pad only the lookup key, so a
short final code can match without consuming bits from the preceding stream. -/
private def Huffman.decodeStream (tree : Huffman) (block : ByteArray)
    (start stop count : Nat) (out : ByteArray) : Except String ByteArray := do
  let mut pos ← streamEnd block start stop
  let mut result := out
  for _ in [:count] do
    let available := min tree.depth.val (pos - start * 8)
    if available == 0 then throw "truncated Huffman stream"
    let key := bitField block (pos - available) available <<< (tree.depth.val - available)
    let some (symbol, bits) := tree.table[key]? | throw "invalid Huffman code"
    if bits == 0 || bits > available then throw "truncated Huffman code"
    result := result.push symbol
    pos := pos - bits
  if pos != start * 8 then throw "unused bits in Huffman stream"
  return result

private def streamSizes (size : Nat) : Nat × Nat :=
  let chunk := (size + 3) / 4
  (chunk, size - 3 * chunk)

/-- With the six-literal minimum (erratum 7297), the first three streams fit
and the last one is at most three bytes shorter. -/
private theorem streamSizes_spec (size : Nat) (minimum : 6 ≤ size) :
    let (chunk, last) := streamSizes size
    3 * chunk + last = size ∧ last ≤ chunk ∧ chunk ≤ last + 3 := by
  dsimp [streamSizes]
  by_cases small : (size + 3) / 4 ≤ 2 <;> omega

private def Huffman.decodeFour (tree : Huffman) (block : ByteArray)
    (start stop size : Nat) : Except String ByteArray := do
  if size < 6 || start + 6 > stop then throw "invalid Huffman jump table"
  let first := start + 6
  let second := first + (← readLE block start 2)
  let third := second + (← readLE block (start + 2) 2)
  let fourth := third + (← readLE block (start + 4) 2)
  if fourth ≥ stop then throw "invalid Huffman stream lengths"
  let (chunk, last) := streamSizes size
  let out ← tree.decodeStream block first second chunk (ByteArray.emptyWithCapacity size)
  let out ← tree.decodeStream block second third chunk out
  let out ← tree.decodeStream block third fourth chunk out
  tree.decodeStream block fourth stop last out

/-- Decode one literals section and return the table for later blocks and
the offset at which the sequences section begins. -/
def decodeLiterals (block : ByteArray) (prev : Option Huffman) (limit : Nat) :
    Except String (ByteArray × Option Huffman × Nat) := do
  let tag ← readLE block 0 1
  let kind := tag % 4
  let fmt := tag / 4 % 4
  if kind < 2 then
    let start := if fmt == 1 then 2 else if fmt == 3 then 3 else 1
    let size := (← readLE block 0 start) >>> (if start == 1 then 3 else 4)
    if size > limit then throw "too many literals"
    if kind == 0 then
      let stop := start + size
      if stop > block.size then throw "truncated raw literals"
      return (block.extract start stop, prev, stop)
    let some value := block[start]? | throw "missing repeated literal"
    return (ByteArray.mk (Array.replicate size value), prev, start + 1)
  let bits := if fmt == 3 then 18 else if fmt == 2 then 14 else 10
  let start := (4 + bits * 2) / 8
  let header ← readLE block 0 start
  let size := (header >>> 4) % (1 <<< bits)
  let stop := start + (header >>> (4 + bits))
  if size > limit then throw "too many literals"
  if stop > block.size then throw "truncated compressed literals"
  let (tree, pos) ← if kind == 2 then readHuffman block start stop else do
    let some tree := prev | throw "missing previous Huffman tree"
    pure (tree, start)
  let out ← if fmt == 0 then
      tree.decodeStream block pos stop size (ByteArray.emptyWithCapacity size)
    else tree.decodeFour block pos stop size
  return (out, some tree, stop)

#guard match decodeLiterals ⟨#[0x18, 97, 98, 99, 0]⟩ none 3 with
  | .ok (out, none, 4) => out == "abc".toUTF8
  | _ => false
#guard match decodeLiterals ⟨#[0x3d, 0, 0, 65, 0]⟩ none 3 with
  | .ok (out, none, 4) => out == "AAA".toUTF8
  | _ => false

-- RFC 8878 Table 25, then four short streams reusing the same tree.
#guard match decodeLiterals ⟨#[0x52, 0x80, 1, 132, 0x43, 0x20, 0x10, 1, 0x69, 0]⟩ none 5 with
  | .ok (out, prev, 9) =>
    let four := ByteArray.mk #[0x77, 0x80, 2, 1, 0, 1, 0, 1, 0, 7, 0x15, 0x49, 0x11, 0]
    match decodeLiterals four prev 7 with
    | .ok (more, _, 13) => out.data == #[0, 1, 2, 4, 5] && more.data == #[0, 0, 1, 1, 2, 2, 5]
    | _ => false
  | _ => false

-- FSE encodes weights 0 and 1, with the final weight 1 inferred.
#guard match decodeLiterals ⟨#[0x32, 0x80, 1, 4, 0x10, 0x3f, 0x1f, 4, 0x0a, 0]⟩ none 3 with
  | .ok (out, some _, 9) => out.data == #[1, 2, 1]
  | _ => false
#guard (decodeLiterals ⟨#[0x35, 0, 65]⟩ none 2).toOption.isNone
#guard (decodeLiterals ⟨#[0x13, 0x40, 0, 3]⟩ none 1).toOption.isNone
#guard (buildHuffman #[3, 1]).toOption.isNone
-- Reject a stream with an unused bit after the requested symbol.
#guard (decodeLiterals ⟨#[0x12, 0xc0, 0, 128, 0x10, 4]⟩ none 1).toOption.isNone

end Lutils.Compression.Zstd
