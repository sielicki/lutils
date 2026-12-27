-- SPDX-License-Identifier: Apache-2.0
import Lutils.Compression.Zstd.FSE

namespace Lutils.Compression.Zstd

-- RFC 8878 §3.1.1.3.2.2 specifies the normalized frequencies. Construct the
-- shared defaults with the same spread and transition rules as custom tables.
private def literalDefault := buildTable 6 #[
  4, 3, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 1, 1, 1,
  2, 2, 2, 2, 2, 2, 2, 2, 2, 3, 2, 1, 1, 1, 1, 1,
  -1, -1, -1, -1]

private def offsetDefault := buildTable 5 #[
  1, 1, 1, 1, 1, 1, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1,
  1, 1, 1, 1, 1, 1, 1, 1, -1, -1, -1, -1, -1]

private def matchDefault := buildTable 6 #[
  1, 4, 3, 2, 2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1,
  1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
  1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, -1, -1,
  -1, -1, -1, -1, -1]

private def sequenceTable (data : ByteArray) (pos mode maxSymbol maxPrecision : Nat)
    (preset : Except String Table) (prev : Option Table) : Except String (Table × Nat) := do
  match mode with
  | 0 => return (← preset, pos)
  | 1 =>
    let sym ← readLE data pos 1
    if sym > maxSymbol then throw "invalid zstd repeated symbol"
    return (⟨0, #[⟨sym, 0, 0⟩]⟩, pos + 1)
  | 2 => readTable data pos maxSymbol maxPrecision
  | _ =>
    let some table := prev | throw "missing previous zstd sequence table"
    return (table, pos)

/-- Length codes partition a contiguous range. Each extra bit doubles the
number of lengths sharing a code. -/
private def lengthCodes (first direct : Nat) (widths : Array Nat) : Array (Nat × Nat) := Id.run do
  let mut codes := #[]
  let mut base := first
  for width in Array.replicate direct 0 ++ widths do
    codes := codes.push (base, width)
    base := base + (1 <<< width)
  return codes

private def literalCodes := lengthCodes 0 16
  #[1, 1, 1, 1, 2, 2, 3, 3, 4, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]

private def matchCodes := lengthCodes 3 32
  #[1, 1, 1, 1, 2, 2, 3, 3, 4, 4, 5, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]

private def lengthSymbol (codes : Array (Nat × Nat)) (n : Nat) :
    Option (UInt8 × Nat × Nat) := do
  for h : i in [:codes.size] do
    let (base, width) := codes[i]
    if base ≤ n && n < base + (1 <<< width) then return (i.toUInt8, width, n - base)
  none

/-- With one sequence, each FSE table is a single symbol (mode 01). Write
the extras in reverse decoding order. The top bit of the explicit offset
value doubles as the stream terminator. -/
def singleSequence (literals distance length : Nat) : Option ByteArray := do
  let (ll, llBits, llExtra) ← lengthSymbol literalCodes literals
  let (ml, mlBits, mlExtra) ← lengthSymbol matchCodes length
  let offset := distance + 3
  let bits := ((((offset <<< mlBits) + mlExtra) <<< llBits) + llExtra)
  let header := ByteArray.mk #[1, 0x54, ll, offset.log2.toUInt8, ml]
  return writeLE header bits (bits.log2 / 8 + 1)

private def readLength (data : ByteArray) (floorBit cursor : Nat)
    (codes : Array (Nat × Nat)) (symbol : Nat) : Except String (Nat × Nat) := do
  let some (base, width) := codes[symbol]? | throw "invalid zstd length code"
  let (extra, pos) ← readBack data floorBit cursor width
  return (base + extra, pos)

structure Offsets where
  first : Nat := 1
  second : Nat := 4
  third : Nat := 8
  deriving BEq

/-- The first entry of the updated history is the distance for this match.
With no literals, the third repeat code inserts a new distance. -/
private def Offsets.update (r : Offsets) (value literals : Nat) : Offsets :=
  if value > 3 then ⟨value - 3, r.first, r.second⟩
  else
    match (if literals == 0 then value + 1 else value) with
    | 1 => r
    | 2 => ⟨r.second, r.first, r.third⟩
    | 3 => ⟨r.third, r.first, r.second⟩
    | _ => ⟨r.first - 1, r.first, r.second⟩

structure History where
  offsets : Offsets := {}
  literals : Option Table := none
  distances : Option Table := none
  matchLengths : Option Table := none

/-- A match may overlap its own destination. Read each byte from the growing
output, keeping the distance fixed as the source advances. -/
private def copyMatch (distance : Nat) (positive : 0 < distance) :
    Nat → (out : ByteArray) → distance ≤ out.size → ByteArray
  | 0, out, _ => out
  | n + 1, out, valid =>
    let b := out[out.size - distance]'(by omega)
    copyMatch distance positive n (out.push b) (by rw [ByteArray.size_push]; omega)

private theorem copyMatch_size (distance : Nat) (positive : 0 < distance)
    (n : Nat) (out : ByteArray) (valid : distance ≤ out.size) :
    (copyMatch distance positive n out valid).size = out.size + n := by
  induction n generalizing out with
  | zero => rfl
  | succ n ih =>
    rw [copyMatch, ih, ByteArray.size_push]
    omega

private def sequenceCount (data : ByteArray) (pos : Nat) : Except String (Nat × Nat) := do
  let first ← readLE data pos 1
  if first < 128 then return (first, pos + 1)
  if first == 255 then return (0x7f00 + (← readLE data (pos + 1) 2), pos + 3)
  return ((first - 128) * 256 + (← readLE data (pos + 1) 1), pos + 2)

/-- Execute sequences directly into the frame output. The compressed block
bounds the input, and the window and remaining block budget bound each copy. -/
def decodeSequences (data literals : ByteArray) (start : Nat) (history : History)
    (frameStart window limit : Nat) (out : ByteArray) : Except String (ByteArray × History) := do
  let (count, pos) ← sequenceCount data start
  if literals.size + 3 * count > limit then throw "oversized zstd sequence block"
  if count == 0 then
    if pos != data.size then throw "trailing zstd sequence bytes"
    return (literals.copySlice 0 out out.size literals.size false, history)
  let modes ← readLE data pos 1
  if modes % 4 != 0 then throw "reserved zstd sequence bits"
  let (ll, pos) ← sequenceTable data (pos + 1) (modes / 64) 35 9 literalDefault history.literals
  let (ofTable, pos) ← sequenceTable data pos (modes / 16 % 4) 31 8 offsetDefault history.distances
  let (ml, pos) ← sequenceTable data pos (modes / 4 % 4) 52 9 matchDefault history.matchLengths
  let floorBit := pos * 8
  let endBit ← streamEnd data pos data.size
  let (initialLL, p) ← readBack data floorBit endBit ll.precision
  let (initialOF, p) ← readBack data floorBit p ofTable.precision
  let (initialML, p) ← readBack data floorBit p ml.precision
  let mut cursor := p
  let mut llState := initialLL
  let mut ofState := initialOF
  let mut mlState := initialML
  let mut offsets := history.offsets
  let mut used := 0
  let mut matchBudget := limit - literals.size
  let mut output := out
  for i in [:count] do
    let ofCell ← ofTable.lookup ofState
    let mlCell ← ml.lookup mlState
    let llCell ← ll.lookup llState
    let (extra, p) ← readBack data floorBit cursor ofCell.symbol
    let (len, p) ← readLength data floorBit p matchCodes mlCell.symbol
    let (lit, p) ← readLength data floorBit p literalCodes llCell.symbol
    cursor := p
    if used + lit > literals.size || len > matchBudget then throw "invalid zstd sequence length"
    output := literals.copySlice used output output.size lit false
    used := used + lit
    matchBudget := matchBudget - len
    offsets := offsets.update ((1 <<< ofCell.symbol) + extra) lit
    let distance := offsets.first
    if h : 0 < distance ∧ distance ≤ output.size - frameStart ∧ distance ≤ window then
      output := copyMatch distance h.1 len output (Nat.le_trans h.2.1 (Nat.sub_le _ _))
    else throw "invalid zstd match distance"
    -- State transitions use a different order from initialization and lengths.
    if i + 1 < count then
      let (llBits, p) ← readBack data floorBit cursor llCell.width
      let (mlBits, p) ← readBack data floorBit p mlCell.width
      let (ofBits, p) ← readBack data floorBit p ofCell.width
      llState := llCell.base + llBits
      mlState := mlCell.base + mlBits
      ofState := ofCell.base + ofBits
      cursor := p
  if cursor != floorBit then throw "unused zstd sequence bits"
  output := literals.copySlice used output output.size (literals.size - used) false
  return (output, ⟨offsets, some ll, some ofTable, some ml⟩)

#guard Offsets.update ⟨8, 4, 2⟩ 3 0 == ⟨7, 8, 4⟩
#guard Offsets.update ⟨8, 4, 2⟩ 1 0 == ⟨4, 8, 2⟩
#guard literalCodes[35]? == some (65536, 16)
#guard matchCodes[52]? == some (65539, 16)

end Lutils.Compression.Zstd
