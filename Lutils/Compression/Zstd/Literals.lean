-- SPDX-License-Identifier: Apache-2.0
/- Zstandard literals sections and Huffman decoding (RFC 8878 §§3.1.1.3.1 and 4.2). -/
import Lutils.Compression.Zstd.FSE

namespace Lutils.Compression.Zstd

private def directWeightsFlag : Nat := 0x80
private def directWeightBits : Nat := 4
private def minFourStreamLiterals : Nat := 6
private def jumpEntryBytes : Nat := 2
private def jumpTableBytes : Nat := 3 * jumpEntryBytes

/-- A prefix indexes the symbol and the number of bits it consumes. -/
structure Huffman where
  depth : Fin (maxHuffmanBits + 1)
  table : Array (UInt8 × Nat)

/-- The unlisted final symbol fills the gap to the next power of two. -/
private def buildHuffman (weights : Array Nat) : Except String Huffman := do
  if weights.size > maxExplicitWeights then throw "too many Huffman weights"
  let mut total := 0
  for w in weights do
    if w > maxHuffmanBits then throw "invalid Huffman weight"
    if w > 0 then total := total + (1 <<< (w - 1))
  if total == 0 then throw "empty Huffman tree"
  let bits := total.log2 + 1
  let depth : Fin (maxHuffmanBits + 1) ←
    if h : bits < maxHuffmanBits + 1 then pure ⟨bits, h⟩ else throw "Huffman tree too deep"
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
  let count := header - (directWeightsFlag - 1)
  let body := start + 1
  let next := body + (if header < directWeightsFlag then header else (count + 1) / 2)
  if next > stop then throw "truncated Huffman tree"
  let weights ← if header < directWeightsFlag then decodeWeights (block.extract body next) else do
    let mut direct : Array Nat := #[]
    for i in [:count] do
      let pair ← readLE block (body + i / 2) 1
      let w := if i % 2 == 0 then pair >>> directWeightBits else pair % (1 <<< directWeightBits)
      direct := direct.push w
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
private theorem streamSizes_spec (size : Nat) (minimum : minFourStreamLiterals ≤ size) :
    let (chunk, last) := streamSizes size
    3 * chunk + last = size ∧ last ≤ chunk ∧ chunk ≤ last + 3 := by
  dsimp [streamSizes]
  unfold minFourStreamLiterals at minimum
  by_cases small : (size + 3) / 4 ≤ 2 <;> omega

private def Huffman.decodeFour (tree : Huffman) (block : ByteArray)
    (start stop size : Nat) : Except String ByteArray := do
  let first := start + jumpTableBytes
  if size < minFourStreamLiterals || first > stop then throw "invalid Huffman jump table"
  let second := first + (← readLE block start jumpEntryBytes)
  let third := second + (← readLE block (start + jumpEntryBytes) jumpEntryBytes)
  let fourth := third + (← readLE block (start + 2 * jumpEntryBytes) jumpEntryBytes)
  if fourth ≥ stop then throw "invalid Huffman stream lengths"
  let (chunk, last) := streamSizes size
  let out ← tree.decodeStream block first second chunk (ByteArray.emptyWithCapacity size)
  let out ← tree.decodeStream block second third chunk out
  let out ← tree.decodeStream block third fourth chunk out
  tree.decodeStream block fourth stop last out

-- Raw and RLE headers use one format bit for the shortest size and two otherwise.
private def literalTypeBits : Nat := 2
private def literalFormatBits : Nat := 2
private def shortTagBits : Nat := literalTypeBits + 1
private def fullTagBits : Nat := literalTypeBits + literalFormatBits
private def rawLiterals : Nat := 0
private def compressedLiterals : Nat := 2
private def twoByteRawFormat : Nat := 1
private def threeByteRawFormat : Nat := 3
private def singleStreamFormat : Nat := 0

/-- The raw literals tag and its encoded width in bytes. -/
def rawLiteralHeader (n : Nat) : Nat × Nat :=
  let pack (fmt bits width : Nat) :=
    ((n <<< bits) + (fmt <<< literalTypeBits) + rawLiterals, width)
  if n < (1 <<< (8 - shortTagBits)) then pack 0 shortTagBits 1
  else if n < (1 <<< (16 - fullTagBits)) then pack twoByteRawFormat fullTagBits 2
  else pack threeByteRawFormat fullTagBits 3

/-- Each compressed header holds two equally wide sizes following the tag. -/
private def compressedSizeBits : Nat → Nat
  | 3 => 18
  | 2 => 14
  | _ => 10

/-- Decode one literals section and return the table for later blocks and
the offset at which the sequences section begins. -/
def decodeLiterals (block : ByteArray) (prev : Option Huffman) (limit : Nat) :
    Except String (ByteArray × Option Huffman × Nat) := do
  let tag ← readLE block 0 1
  let kind := tag % (1 <<< literalTypeBits)
  let fmt := (tag >>> literalTypeBits) % (1 <<< literalFormatBits)
  if kind < compressedLiterals then
    let start := if fmt == twoByteRawFormat then 2 else if fmt == threeByteRawFormat then 3 else 1
    let size := (← readLE block 0 start) >>> (if start == 1 then shortTagBits else fullTagBits)
    if size > limit then throw "too many literals"
    if kind == rawLiterals then
      let stop := start + size
      if stop > block.size then throw "truncated raw literals"
      return (block.extract start stop, prev, stop)
    let some value := block[start]? | throw "missing repeated literal"
    return (ByteArray.mk (Array.replicate size value), prev, start + 1)
  let bits := compressedSizeBits fmt
  let start := (fullTagBits + bits * 2) / 8
  let header ← readLE block 0 start
  let size := (header >>> fullTagBits) % (1 <<< bits)
  let stop := start + (header >>> (fullTagBits + bits))
  if size > limit then throw "too many literals"
  if stop > block.size then throw "truncated compressed literals"
  let (tree, pos) ← if kind == compressedLiterals then readHuffman block start stop else do
    let some tree := prev | throw "missing previous Huffman tree"
    pure (tree, start)
  let out ← if fmt == singleStreamFormat then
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
