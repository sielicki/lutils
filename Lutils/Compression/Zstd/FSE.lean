-- SPDX-License-Identifier: Apache-2.0
/- Zstandard bit streams and finite state entropy, RFC 8878 §4.1. -/
import Lutils.Shared.RoundUp

namespace Lutils.Compression.Zstd

def bitsPerByte : Nat := 8

/-- Include the last byte even if only its low bits belong to the field. -/
@[inline] def bytesForBits (bits : Nat) : Nat := ceilDiv bits bitsPerByte

theorem bytesForBits_bounds (bits : Nat) :
    bits ≤ bytesForBits bits * 8 ∧ bytesForBits bits * 8 < bits + 8 :=
  ceilDiv_bounds bits (d := 8) (by decide)

private def precisionBits : Nat := 4
private def minPrecision : Nat := 5
private def zeroRunBits : Nat := 2
private def zeroRunContinuation : Nat := (1 <<< zeroRunBits) - 1

-- At most 256 byte symbols, with the last Huffman weight inferred.
def maxExplicitWeights : Nat := 255
def maxHuffmanBits : Nat := 11
private def maxWeightPrecision : Nat := 6

/-- Read a little-endian field at an absolute bit offset. Lookahead past the
input yields zeroes. Callers validate the number of bits actually consumed. -/
def bitField (data : ByteArray) (bitPos width : Nat) : Nat := Id.run do
  if width == 0 then return 0
  let first := bitPos / bitsPerByte
  let shift := bitPos % bitsPerByte
  let mut word := 0
  for i in [:bytesForBits (shift + width)] do
    if h : first + i < data.size then
      word := word + (data[first + i].toNat <<< (bitsPerByte * i))
  return (word >>> shift) &&& ((1 <<< width) - 1)

def readLE (data : ByteArray) (pos count : Nat) : Except String Nat := do
  if pos + count > data.size then throw "truncated zstd field"
  return bitField data (bitsPerByte * pos) (bitsPerByte * count)

def writeLE (out : ByteArray) (value count : Nat) : ByteArray := Id.run do
  let mut bytes := out
  for i in [:count] do bytes := bytes.push (value >>> (bitsPerByte * i)).toUInt8
  return bytes

/-- The high one bit of the last byte terminates a backwards stream. -/
def streamEnd (data : ByteArray) (start stop : Nat) : Except String Nat := do
  if start >= stop || stop > data.size then throw "invalid zstd bit stream"
  let last ← readLE data (stop - 1) 1
  if last == 0 then throw "missing zstd stream terminator"
  return (stop - 1) * bitsPerByte + last.log2

def readBack (data : ByteArray) (floorBit pos width : Nat) : Except String (Nat × Nat) :=
  if floorBit + width ≤ pos then .ok (bitField data (pos - width) width, pos - width)
  else .error "truncated zstd bit stream"

/-- A successful backwards read neither reuses bits nor enters the table header. -/
theorem readBack_bounds (data : ByteArray) (floorBit pos width value next : Nat)
    (h : readBack data floorBit pos width = .ok (value, next)) :
    floorBit ≤ next ∧ next + width = pos := by
  unfold readBack at h
  split at h
  · cases h
    omega
  · contradiction

structure Cell where
  symbol : Nat
  width : Nat
  base : Nat

structure Table where
  precision : Nat
  cells : Array Cell

def Table.lookup (table : Table) (state : Nat) : Except String Cell :=
  match table.cells[state]? with
  | some cell => .ok cell
  | none => .error "invalid zstd FSE state"

/-- The FSE spread step is fixed by the format. Adding three makes it odd,
so cycling through a power-of-two table visits every slot. -/
private def spreadStride (size : Nat) : Nat := size / 2 + size / 8 + 3

-- Every distribution table has precision ≥ 5, hence a size divisible by 16.
private theorem spreadStride_odd (n : Nat) : spreadStride (16 * n) % 2 = 1 := by
  unfold spreadStride
  omega

#guard [32, 64, 256, 512].map spreadStride == [23, 43, 163, 323]

/-- The negative frequencies occupy the last slots in descending order.
The other occurrences follow an odd stride modulo the power-of-two size. -/
def buildTable (precision : Nat) (freq : Array Int) : Except String Table := do
  let size := 1 <<< precision
  let mut symbols := #[]
  let mut rare := #[]
  for h : sym in [:freq.size] do
    let n := freq[sym]
    if n.natAbs >= size then throw "invalid zstd FSE probability"
    if n == -1 then rare := rare.push sym
    else
      for _ in [:n.toNat] do symbols := symbols.push sym
  if symbols.size + rare.size != size then throw "incomplete zstd FSE distribution"
  let mut slots := Array.replicate size 0
  let stride := spreadStride size
  let mut used := 0
  for i in [:size] do
    let j := i * stride % size
    let some sym := (if j < symbols.size then symbols[used]? else rare[size - 1 - j]?)
      | throw "invalid zstd FSE spread"
    if j < symbols.size then used := used + 1
    if h : j < slots.size then slots := slots.set j sym
  -- Number each symbol's states from its frequency up to twice that frequency
  -- minus one. The leading bit identifies the width of its next-state range.
  let mut next := freq.map Int.natAbs
  let mut cells := #[]
  for sym in slots do
    if h : sym < next.size then
      let n := next[sym]
      let width := precision - n.log2
      cells := cells.push (Cell.mk sym width ((n <<< width) - size))
      next := next.set sym (n + 1)
    else throw "invalid zstd FSE symbol"
  return ⟨precision, cells⟩

/-- There are remaining + 2 choices, including the special -1 count.
The short codes have one fewer bit than the long codes. -/
private def frequency (data : ByteArray) (pos remaining : Nat) : Int × Nat :=
  let width := (remaining + 1).log2
  let cutoff := (1 <<< (width + 1)) - (remaining + 2)
  let low := bitField data pos width
  if low < cutoff then (Int.ofNat low - 1, pos + width)
  else
    let high := bitField data (pos + width) 1
    (Int.ofNat (low + high * ((1 <<< width) - cutoff)) - 1, pos + width + 1)

/-- Table descriptions run forwards. Return the first whole byte after the
distribution. Bound both the symbol count and the zero-run extensions. -/
def readTable (data : ByteArray) (start maxSymbol maxPrecision : Nat) :
    Except String (Table × Nat) := do
  let precision := (← readLE data start 1) % (1 <<< precisionBits) + minPrecision
  if precision > maxPrecision then throw "zstd FSE table too large"
  let mut pos := start * bitsPerByte + precisionBits
  let mut remaining := 1 <<< precision
  let mut counts : Array Int := #[]
  for _ in [:maxSymbol + 1] do
    if remaining == 0 then break
    if counts.size > maxSymbol then throw "too many zstd FSE symbols"
    let (count, stop) := frequency data pos remaining
    if count.natAbs > remaining then throw "invalid zstd FSE distribution"
    remaining := remaining - count.natAbs
    counts := counts.push count
    pos := stop
    if count == 0 then
      for _ in [:maxSymbol + 1] do
        let run := bitField data pos zeroRunBits
        pos := pos + zeroRunBits
        if counts.size + run > maxSymbol then throw "invalid zstd FSE zero run"
        for _ in [:run] do counts := counts.push 0
        if run < zeroRunContinuation then break
  if remaining != 0 || pos > data.size * bitsPerByte then throw "truncated zstd FSE distribution"
  return (← buildTable precision counts, bytesForBits pos)

/-- Huffman weights use two alternating states. When a transition would
overrun the stream, both current states supply their final symbols. -/
def decodeWeights (data : ByteArray) : Except String (Array Nat) := do
  let (table, start) ← readTable data 0 maxHuffmanBits maxWeightPrecision
  let floorBit := start * bitsPerByte
  let endBit ← streamEnd data start data.size
  let (first, pos) ← readBack data floorBit endBit table.precision
  let (second, pos) ← readBack data floorBit pos table.precision
  let mut a := first
  let mut b := second
  let mut cursor := pos
  let mut weights := #[]
  -- Leave room for the other state's final symbol.
  for _ in [:maxExplicitWeights - 1] do
    let cell ← table.lookup a
    weights := weights.push cell.symbol
    if cursor < floorBit + cell.width then
      return weights.push (← table.lookup b).symbol
    cursor := cursor - cell.width
    a := b
    b := cell.base + bitField data cursor cell.width
  throw "too many zstd Huffman weights"

#guard bitField ⟨#[0xf0, 0xa5]⟩ 4 8 == 0x5f
#guard (streamEnd ⟨#[0, 0x31]⟩ 0 2).toOption == some 13
-- Two equally frequent weights. Initial states 0 and 31, no transition bits.
#guard (decodeWeights ⟨#[0x10, 0x3f, 0x1f, 0x04]⟩).toOption == some #[0, 1]
#guard (decodeWeights ⟨#[0]⟩).toOption.isNone

end Lutils.Compression.Zstd
