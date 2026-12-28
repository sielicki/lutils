-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
import Lutils.Compression.Bzip2Format
import Lutils.Shared.LegacySum
import Lutils.Shared.RoundUp

namespace Lutils.Compression
open Bzip2Format

namespace Bzip2Decode

private def headerMagic : Nat := 0x425a68  -- BZh
private def headerMagicBits : Nat := 3 * bitsPerByte
private def blockSizeUnit : Nat := 100000
private def footerBytes : Nat := (markerBits + crcBits) / bitsPerByte
private def headerBytes : Nat := headerMagicBits / bitsPerByte + 1  -- level digit
private def minMemberBytes : Nat := headerBytes + footerBytes

/-- Bound successful reads by the minimum encoded size. One more attempt
lets a truncated record reach the reader's normal error path. -/
private def readBudget (bytes minBytes : Nat) : Nat := bytes / minBytes + 1

private theorem readBudget_exceeds (bytes minBytes : Nat) (h : 0 < minBytes) :
    bytes < readBudget bytes minBytes * minBytes :=
  (Nat.div_lt_iff_lt_mul h).mp (Nat.lt_succ_self (bytes / minBytes))

/-- Only member boundaries skip padding. Adjacent blocks can share a byte. -/
private def nextByteBoundary (pos : Nat) : Nat := ceilDiv pos bitsPerByte * bitsPerByte

private theorem nextByteBoundary_spec (pos : Nat) :
    pos ≤ nextByteBoundary pos ∧ nextByteBoundary pos < pos + 8 ∧ nextByteBoundary pos % 8 = 0 := by
  have bounds := ceilDiv_bounds pos (d := 8) (by decide)
  exact ⟨bounds.1, bounds.2, Nat.mul_mod_left (ceilDiv pos 8) 8⟩

#guard [0, 1, 7, 8, 9].map nextByteBoundary == [0, 8, 8, 8, 16]
#guard readBudget 13 minMemberBytes == 1 && readBudget 14 minMemberBytes == 2

private structure Input where
  data : ByteArray
  pos : Nat := 0

private def Input.remainingBits (input : Input) : Nat :=
  input.data.size * bitsPerByte - input.pos

private abbrev Decoder := StateT Input (Except String)

@[inline] private def readBit (data : ByteArray) (pos : Nat) : Except String Nat := do
  let some b := data[pos / bitsPerByte]? | throw "truncated bzip2 input"
  return (b.toNat >>> msbShift bitsPerByte (pos % bitsPerByte)) &&& 1

private def bits (width : Nat) : Decoder Nat := fun input => do
  let mut value := 0
  for p in [input.pos:input.pos + width] do
    value := 2 * value + (← readBit input.data p)
  return (value, {input with pos := input.pos + width})

private def readAlphabet : Decoder (Array Nat) := do
  let groups ← bits alphabetGroupCount
  let mut alphabet := #[]
  for i in [:alphabetGroupCount] do
    if groups &&& (1 <<< msbShift alphabetGroupCount i) != 0 then
      let mask ← bits alphabetGroupSize
      for j in [:alphabetGroupSize] do
        if mask &&& (1 <<< msbShift alphabetGroupSize j) != 0 then
          alphabet := alphabet.push (alphabetGroupSize * i + j)
  if alphabet.isEmpty then throw "empty bzip2 alphabet"
  return alphabet

-- Selectors and byte ranks use independent move-to-front lists.
private def toFront (items : Array Nat) (rank : Nat) : Array Nat := Id.run do
  let mut order := items
  for i in [:rank] do
    order := order.swapIfInBounds (rank - i) (rank - i - 1)
  return order

private def readSelectors (groups : Nat) : Decoder (Array Nat) := do
  let count ← bits selectorCountBits
  if count == 0 then throw "missing bzip2 selectors"
  let mut order := Array.range groups
  let mut selections := #[]
  for _ in [:count] do
    let mut rank := 0
    for _ in [:groups] do
      if (← bits 1) == 0 then break
      rank := rank + 1
    let some group := order[rank]? | throw "invalid bzip2 selector"
    selections := selections.push group
    order := toFront order rank
  return selections

-- The delta code permits alternating increments and decrements. Each
-- iteration consumes at least one bit, even if the net change is zero.
private def readLength (initial : Nat) : Decoder Nat := do
  let input ← get
  let mut width := initial
  for _ in [:input.remainingBits + 1] do
    if width == 0 || width > maxCodeLength then throw "invalid bzip2 code length"
    if (← bits 1) == 0 then return width
    width := if (← bits 1) == 0 then width + 1 else width - 1
  throw "truncated bzip2 code length"

/-- Canonical Huffman codes grouped by length, in symbol order within each length. -/
private abbrev Table := Array (Array Nat)

private def readTable (symbols : Nat) : Decoder Table := do
  let mut width ← bits initialLengthBits
  let mut lengths := #[]
  for _ in [:symbols] do
    width ← readLength width
    lengths := lengths.push width
  let mut free := 1
  let mut table := #[]
  for n in [1:maxCodeLength + 1] do
    let mut row := #[]
    for h : sym in [:lengths.size] do
      if lengths[sym] == n then row := row.push sym
    if row.size > 2 * free then throw "oversubscribed bzip2 code"
    free := 2 * free - row.size
    table := table.push row
  return table

-- Codes not assigned at the current length each split into two children.
private def readSymbol (table : Table) : Decoder Nat := fun input => do
  let mut pos := input.pos
  let mut code := 0
  for row in table do
    code := code * 2 + (← readBit input.data pos)
    pos := pos + 1
    if h : code < row.size then return (row[code], {input with pos})
    code := code - row.size
  throw "invalid bzip2 symbol"

-- A RUNA or RUNB digit adds one or two copies of the current weight.
-- Check before expanding so an arbitrary string of digits stays bounded.
private def runCount (size limit weight symbol : Nat) : Option Nat :=
  let count := if symbol == 0 then weight else 2 * weight
  if size + count ≤ limit then some count else none

private theorem runCount_bounds (size limit weight symbol count : Nat)
    (h : runCount size limit weight symbol = some count) :
    weight ≤ count ∧ count ≤ 2 * weight ∧ size + count ≤ limit := by
  simp only [runCount] at h
  by_cases hz : (symbol == 0) = true
  · rw [ite_eq_left hz] at h
    split at h <;> cases h <;> omega
  · rw [ite_eq_right hz] at h
    split at h <;> cases h <;> omega

/-- Each selector covers at most 50 symbols. Runs can span selector boundaries. -/
private def readColumn (limit : Nat) : Decoder ByteArray := do
  let alphabet ← readAlphabet
  let eob := endOfBlock alphabet.size
  let groups ← bits tableCountBits
  if groups < minTables || groups > maxTables then throw "invalid bzip2 table count"
  let selectors ← readSelectors groups
  let mut tables := #[]
  for _ in [:groups] do
    tables := tables.push (← readTable (symbolCount alphabet.size))
  let mut order := alphabet
  let mut column := ByteArray.empty
  let mut weight := 1
  for group in selectors do
    let some table := tables[group]? | throw "invalid bzip2 selector"
    for _ in [:symbolsPerSelector] do
      let sym ← readSymbol table
      if sym == eob then return column
      if sym < runSymbolCount then
        let some count := runCount column.size limit weight sym
          | throw "bzip2 block exceeds size limit"
        let some b := order[0]? | throw "empty bzip2 alphabet"
        for _ in [:count] do column := column.push b.toUInt8
        weight := runSymbolCount * weight
      else
        if column.size >= limit then throw "bzip2 block exceeds size limit"
        let rank := sym - 1
        let some b := order[rank]? | throw "invalid bzip2 character rank"
        order := toFront order rank
        column := column.push b.toUInt8
        weight := 1
  throw "missing bzip2 end-of-block symbol"

/-- Stable counting sort of the last column maps each row to the next rotation. -/
private def nextRows (column : ByteArray) : Array Nat := Id.run do
  let mut starts := Array.replicate UInt8.size 0
  for b in column do
    starts := starts.setIfInBounds b.toNat (starts.getD b.toNat 0 + 1)
  let mut total := 0
  for i in [:UInt8.size] do
    let count := starts.getD i 0
    starts := starts.setIfInBounds i total
    total := total + count
  let mut rows := Array.replicate column.size 0
  for h : i in [:column.size] do
    let b := column[i].toNat
    let pos := starts.getD b 0
    rows := rows.setIfInBounds pos i
    starts := starts.setIfInBounds b (pos + 1)
  return rows

-- Fixed bit-flip intervals in the original Bzip2 wire format, used only
-- when the block randomization flag is set by a pre-0.9.5 encoder.
-- https://commons.apache.org/proper/commons-compress/xref/org/apache/commons/compress/compressors/bzip2/Rand.html
private def intervals : Array Nat := #[
  619, 720, 127, 481, 931, 816, 813, 233, 566, 247, 985, 724, 205, 454, 863, 491,
  741, 242, 949, 214, 733, 859, 335, 708, 621, 574, 73, 654, 730, 472, 419, 436,
  278, 496, 867, 210, 399, 680, 480, 51, 878, 465, 811, 169, 869, 675, 611, 697,
  867, 561, 862, 687, 507, 283, 482, 129, 807, 591, 733, 623, 150, 238, 59, 379,
  684, 877, 625, 169, 643, 105, 170, 607, 520, 932, 727, 476, 693, 425, 174, 647,
  73, 122, 335, 530, 442, 853, 695, 249, 445, 515, 909, 545, 703, 919, 874, 474,
  882, 500, 594, 612, 641, 801, 220, 162, 819, 984, 589, 513, 495, 799, 161, 604,
  958, 533, 221, 400, 386, 867, 600, 782, 382, 596, 414, 171, 516, 375, 682, 485,
  911, 276, 98, 553, 163, 354, 666, 933, 424, 341, 533, 870, 227, 730, 475, 186,
  263, 647, 537, 686, 600, 224, 469, 68, 770, 919, 190, 373, 294, 822, 808, 206,
  184, 943, 795, 384, 383, 461, 404, 758, 839, 887, 715, 67, 618, 276, 204, 918,
  873, 777, 604, 560, 951, 160, 578, 722, 79, 804, 96, 409, 713, 940, 652, 934,
  970, 447, 318, 353, 859, 672, 112, 785, 645, 863, 803, 350, 139, 93, 354, 99,
  820, 908, 609, 772, 154, 274, 580, 184, 79, 626, 630, 742, 653, 282, 762, 623,
  680, 81, 927, 626, 789, 125, 411, 521, 938, 300, 821, 78, 343, 175, 128, 250,
  170, 774, 972, 275, 999, 639, 495, 78, 352, 126, 857, 956, 358, 619, 580, 124,
  737, 594, 701, 612, 669, 112, 134, 694, 363, 992, 809, 743, 168, 974, 944, 375,
  748, 52, 600, 747, 642, 182, 862, 81, 344, 805, 988, 739, 511, 655, 814, 334,
  249, 515, 897, 955, 664, 981, 649, 113, 974, 459, 893, 228, 433, 837, 553, 268,
  926, 240, 102, 654, 459, 51, 686, 754, 806, 760, 493, 403, 415, 394, 687, 700,
  946, 670, 656, 610, 738, 392, 760, 799, 887, 653, 978, 321, 576, 617, 626, 502,
  894, 679, 243, 440, 680, 879, 194, 572, 640, 724, 926, 56, 204, 700, 707, 151,
  457, 449, 797, 195, 791, 558, 945, 679, 297, 59, 87, 824, 713, 663, 412, 693,
  342, 606, 134, 108, 571, 364, 631, 212, 174, 643, 304, 329, 343, 97, 430, 751,
  497, 314, 983, 374, 822, 928, 140, 206, 73, 263, 980, 736, 876, 478, 430, 305,
  170, 514, 364, 692, 829, 82, 855, 953, 676, 246, 369, 970, 294, 750, 807, 827,
  150, 790, 288, 923, 804, 378, 215, 828, 592, 281, 565, 555, 710, 82, 896, 831,
  547, 261, 524, 462, 293, 465, 502, 56, 661, 821, 976, 991, 658, 869, 905, 758,
  745, 193, 768, 550, 608, 933, 378, 286, 215, 979, 792, 961, 61, 688, 793, 644,
  986, 403, 106, 366, 905, 644, 372, 567, 466, 434, 645, 210, 389, 550, 919, 135,
  780, 773, 635, 389, 707, 100, 626, 958, 165, 504, 920, 176, 193, 713, 857, 265,
  203, 50, 668, 108, 645, 990, 626, 197, 510, 357, 358, 850, 858, 364, 936, 638]

-- Bzip2 uses the same MSB-first polynomial as POSIX cksum, with a
-- different seed and no length suffix.
private def crcTable : Array UInt32 :=
  (Array.range UInt8.size).map fun i => LegacySum.crcStep 0 i.toUInt8

@[inline] private def crcByte (crc : UInt32) (b : UInt8) : UInt32 :=
  let highByte := crc >>> (crcBits - bitsPerByte).toUInt32
  let index := highByte.toNat ^^^ b.toNat
  (crc <<< bitsPerByte.toUInt32) ^^^ crcTable.getD index 0

/-- Walk the BWT permutation exactly once per encoded byte. Four equal
bytes consume a fifth byte giving the number of additional copies. -/
private def restore (column : ByteArray) (origin : Nat) (randomized : Bool)
    (expected : UInt32) (initial : ByteArray) : Except String ByteArray := do
  if origin >= column.size then throw "invalid bzip2 rotation"
  let rows := nextRows column
  let mut row := origin
  let mut flip := 0
  let mut remaining := 0
  let mut last : UInt8 := 0
  let mut same := 0
  let mut out := initial
  let mut crc := blockCRCSeed
  for _ in [:column.size] do
    let some next := rows[row]? | throw "invalid bzip2 rotation"
    row := next
    let some raw := column[row]? | throw "invalid bzip2 rotation"
    let mut b := raw
    if randomized then
      if remaining == 0 then
        remaining := intervals.getD flip 0
        flip := (flip + 1) % intervals.size
      remaining := remaining - 1
      if remaining == 1 then b := b ^^^ 1
    if same == runPrefixLength then
      for _ in [:b.toNat] do
        out := out.push last
        crc := crcByte crc last
      same := 0
    else
      same := if b == last then same + 1 else 1
      last := b
      out := out.push b
      crc := crcByte crc b
  if same == runPrefixLength then throw "missing bzip2 run count"
  if (~~~crc) != expected then throw "bzip2 block CRC mismatch"
  return out

private def readMember (initial : ByteArray) : Decoder ByteArray := do
  if (← bits headerMagicBits) != headerMagic then throw "invalid bzip2 header"
  let level ← bits bitsPerByte
  if level < '1'.toNat || level > '9'.toNat then throw "invalid bzip2 block size"
  let limit := (level - '0'.toNat) * blockSizeUnit
  let mut combined : UInt32 := 0
  let mut out := initial
  -- Each block consumes at least the same marker and CRC widths as the footer.
  let input ← get
  for _ in [:readBudget input.data.size footerBytes] do
    let marker ← bits markerBits
    let crc := (← bits crcBits).toUInt32
    if marker == endMarker then
      if combined != crc then throw "bzip2 stream CRC mismatch"
      let cursor ← get
      set {cursor with pos := nextByteBoundary cursor.pos}
      return out
    if marker != blockMarker then throw "invalid bzip2 block marker"
    let randomized := (← bits 1) == 1
    let origin ← bits originBits
    if origin >= limit then throw "invalid bzip2 rotation"
    let column ← readColumn limit
    match restore column origin randomized crc out with
    | .error e => throw e
    | .ok bytes => out := bytes
    combined := combineCRC combined crc
  throw "missing bzip2 footer"

end Bzip2Decode

open Bzip2Decode in
/-- Decode a sequence of complete Bzip2 members, including empty members.
Each member consumes at least four header bytes and ten footer bytes. -/
def bzip2Decode (data : ByteArray) : Except String ByteArray := do
  let mut input : Input := {data}
  let mut out := ByteArray.empty
  for _ in [:readBudget data.size minMemberBytes] do
    let (bytes, cursor) ← (readMember out).run input
    if cursor.pos == data.size * bitsPerByte then return bytes
    input := cursor
    out := bytes
  throw "invalid bzip2 member"

namespace Bzip2Decode

-- The worked example at https://github.com/google/wuffs/blob/main/std/bzip2/README.md
private def sample := ByteArray.mk #[
  0x42, 0x5a, 0x68, 0x39, 0x31, 0x41, 0x59, 0x26, 0x53, 0x59, 0x76, 0xa7, 0x09,
  0x95, 0x00, 0x00, 0x00, 0x81, 0x80, 0x38, 0x00, 0x10, 0x00, 0x20, 0x00, 0x21,
  0x9a, 0x68, 0x33, 0x4d, 0x30, 0x91, 0xe2, 0xee, 0x48, 0xa7, 0x0a, 0x12, 0x0e,
  0xd4, 0xe1, 0x32, 0xa0]

-- Two copies of the 227-bit block above, without padding between blocks.
private def twoBlocks := ByteArray.mk #[
  0x42, 0x5a, 0x68, 0x39, 0x31, 0x41, 0x59, 0x26, 0x53, 0x59, 0x76, 0xa7, 0x09,
  0x95, 0x00, 0x00, 0x00, 0x81, 0x80, 0x38, 0x00, 0x10, 0x00, 0x20, 0x00, 0x21,
  0x9a, 0x68, 0x33, 0x4d, 0x30, 0x91, 0xe6, 0x28, 0x2b, 0x24, 0xca, 0x6b, 0x2e,
  0xd4, 0xe1, 0x32, 0xa0, 0x00, 0x00, 0x10, 0x30, 0x07, 0x00, 0x02, 0x00, 0x04,
  0x00, 0x04, 0x33, 0x4d, 0x06, 0x69, 0xa6, 0x12, 0x3c, 0x5d, 0xc9, 0x14, 0xe1,
  0x42, 0x42, 0x6f, 0xa4, 0x6a, 0xfc]

#guard bzip2Decode sample = .ok "abraca".toUTF8
#guard bzip2Decode twoBlocks = .ok "abracaabraca".toUTF8
#guard bzip2Decode (sample ++ sample) = .ok "abracaabraca".toUTF8
#guard bzip2Decode (ByteArray.mk #[
  0x42, 0x5a, 0x68, 0x31, 0x17, 0x72, 0x45, 0x38, 0x50, 0x90, 0, 0, 0, 0]) = .ok ByteArray.empty
-- Run of 32 NUL bytes, https://go.dev/src/compress/bzip2/bzip2_test.go
#guard bzip2Decode (ByteArray.mk #[
  0x42, 0x5a, 0x68, 0x39, 0x31, 0x41, 0x59, 0x26, 0x53, 0x59, 0xb5, 0xaa, 0x50,
  0x98, 0x00, 0x00, 0x00, 0x60, 0x00, 0x40, 0x00, 0x00, 0x04, 0x20, 0x00, 0x21,
  0x00, 0x82, 0x83, 0x17, 0x72, 0x45, 0x38, 0x50, 0x90, 0xb5, 0xaa, 0x50, 0x98]) =
    .ok (ByteArray.mk (Array.replicate 32 0))
#guard bzip2Decode (sample.extract 0 42) = .error "truncated bzip2 input"
#guard bzip2Decode (sample.set! 10 0) = .error "bzip2 block CRC mismatch"
#guard bzip2Decode (sample.set! 42 0) = .error "bzip2 stream CRC mismatch"
#guard bzip2Decode (sample.set! 16 0xff) = .error "invalid bzip2 rotation"
#guard runCount 99998 100000 2 0 == some 2
#guard runCount 99998 100000 2 1 == none

end Bzip2Decode
end Lutils.Compression
