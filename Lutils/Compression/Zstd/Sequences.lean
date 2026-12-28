-- SPDX-License-Identifier: Apache-2.0
import Lutils.Compression.History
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

private def minMatchLength : Nat := 3
private def matchCodes := lengthCodes minMatchLength 32
  #[1, 1, 1, 1, 2, 2, 3, 3, 4, 4, 5, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]

private def lengthSymbol (codes : Array (Nat × Nat)) (n : Nat) :
    Option (UInt8 × Nat × Nat) := do
  for h : i in [:codes.size] do
    let (base, width) := codes[i]
    if base ≤ n && n < base + (1 <<< width) then return (i.toUInt8, width, n - base)
  none

-- The two-bit fields from high to low are LL, OF, ML and a reserved zero.
private def modeBits := 2
private def modeMask := (1 <<< modeBits) - 1
private def matchShift := modeBits
private def offsetShift := matchShift + modeBits
private def literalShift := offsetShift + modeBits
private def maxLengthPrecision := 9
private def maxOffsetPrecision := 8
private def maxOffsetSymbol := 31

private def tableMode (modes shift : Nat) : Nat := (modes >>> shift) &&& modeMask

private def singleSymbolModes : UInt8 :=
  ((1 <<< literalShift) ||| (1 <<< offsetShift) ||| (1 <<< matchShift) : Nat).toUInt8

/-- The first three offset values refer to history, so explicit distances
start at value four. -/
private def repeatValues : Nat := 3

private def explicitOffset (distance : Nat) : Nat := distance + repeatValues

/-- With one sequence, each FSE table is a single symbol (mode 01). Write
the extras in reverse decoding order. The top bit of the explicit offset
value doubles as the stream terminator. -/
def singleSequence (literals distance length : Nat) : Option ByteArray := do
  let (ll, llBits, llExtra) ← lengthSymbol literalCodes literals
  let (ml, mlBits, mlExtra) ← lengthSymbol matchCodes length
  let offset := explicitOffset distance
  let bits := ((((offset <<< mlBits) + mlExtra) <<< llBits) + llExtra)
  let header := ByteArray.mk #[1, singleSymbolModes, ll, offset.log2.toUInt8, ml]
  return writeLE header bits (bytesForBits (bits.log2 + 1))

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
  if value > repeatValues then ⟨value - repeatValues, r.first, r.second⟩
  else
    match (if literals == 0 then value + 1 else value) with
    | 1 => r
    | 2 => ⟨r.second, r.first, r.third⟩
    | 3 => ⟨r.third, r.first, r.second⟩
    | _ => ⟨r.first - 1, r.first, r.second⟩

private theorem Offsets.update_explicit (r : Offsets) (distance literals : Nat)
    (positive : 0 < distance) :
    r.update (explicitOffset distance) literals = ⟨distance, r.first, r.second⟩ := by
  have fresh : distance + repeatValues > repeatValues := by omega
  unfold Offsets.update explicitOffset
  rw [ite_eq_left fresh, Nat.add_sub_cancel]

structure History where
  offsets : Offsets := {}
  literals : Option Table := none
  distances : Option Table := none
  matchLengths : Option Table := none

private def twoByteTag := 0x80
private def threeByteTag := 0xff

/-- Each two-byte prefix covers 256 counts. The three-byte form starts
immediately after the range of the last prefix, 0xfe. -/
private def countBase (tag : Nat) : Nat := (tag - twoByteTag) * UInt8.size

private def sequenceCount (data : ByteArray) (pos : Nat) : Except String (Nat × Nat) := do
  let first ← readLE data pos 1
  if first < twoByteTag then return (first, pos + 1)
  let extra := if first == threeByteTag then 2 else 1
  let low ← readLE data (pos + 1) extra
  return (countBase first + low, pos + 1 + extra)

#guard (sequenceCount ⟨#[0x7f]⟩ 0).toOption == some (127, 1)
#guard (sequenceCount ⟨#[0x80, 0x80]⟩ 0).toOption == some (128, 2)
#guard (sequenceCount ⟨#[0xfe, 0xff]⟩ 0).toOption == some (0x7eff, 2)
#guard (sequenceCount ⟨#[0xff, 0, 0]⟩ 0).toOption == some (0x7f00, 3)
#guard (sequenceCount ⟨#[0xff, 0]⟩ 0).toOption.isNone
#guard singleSymbolModes == 0x54
#guard [literalShift, offsetShift, matchShift].map (tableMode 0x6c) == [1, 2, 3]

/-- Execute sequences directly into the frame output. The compressed block
bounds the input, and the window and remaining block budget bound each copy. -/
def decodeSequences (data literals : ByteArray) (start : Nat) (history : History)
    (frameStart window limit : Nat) (out : ByteArray) : Except String (ByteArray × History) := do
  let (count, pos) ← sequenceCount data start
  if literals.size + minMatchLength * count > limit then throw "oversized zstd sequence block"
  if count == 0 then
    if pos != data.size then throw "trailing zstd sequence bytes"
    return (literals.copySlice 0 out out.size literals.size false, history)
  let modes ← readLE data pos 1
  if modes &&& modeMask != 0 then throw "reserved zstd sequence bits"
  let (ll, pos) ← sequenceTable data (pos + 1) (tableMode modes literalShift)
    (literalCodes.size - 1) maxLengthPrecision literalDefault history.literals
  let (ofTable, pos) ← sequenceTable data pos (tableMode modes offsetShift)
    maxOffsetSymbol maxOffsetPrecision offsetDefault history.distances
  let (ml, pos) ← sequenceTable data pos (tableMode modes matchShift)
    (matchCodes.size - 1) maxLengthPrecision matchDefault history.matchLengths
  let floorBit := pos * bitsPerByte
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
