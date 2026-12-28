-- SPDX-License-Identifier: Apache-2.0
import Lutils.Compression.Bzip2Format
import Lutils.Shared.LegacySum
import Lutils.Shared.RoundUp

namespace Lutils.Compression
open Bzip2Format

namespace Bzip2Encoder

private def inputChunkSize : Nat := 64 * 1024
private def maxRunLength : Nat := 255

/-- Hold at most seven unwritten bits between fields, including across block boundaries. -/
private structure Writer where
  bytes : ByteArray
  pending : Nat := 0
  count : Nat := 0

private def Writer.put (out : Writer) (width value : Nat) : Writer := Id.run do
  let bits := (out.pending <<< width) ||| value
  let count := out.count + width
  let pending := count % bitsPerByte
  let mut bytes := out.bytes
  for i in [:count / bitsPerByte] do
    bytes := bytes.push (bits >>> (count - bitsPerByte * (i + 1))).toUInt8
  return ⟨bytes, bits % (1 <<< pending), pending⟩

private def Writer.finish (out : Writer) : ByteArray :=
  if out.count == 0 then out.bytes
  else out.bytes.push (out.pending <<< (bitsPerByte - out.count)).toUInt8

private def blockCRC (data : ByteArray) : UInt32 :=
  ~~~(foldBytes LegacySum.crcStep blockCRCSeed data)

/-- Four equal bytes require a count even when the run ends at exactly four. -/
private def packRuns (data : ByteArray) : ByteArray := Id.run do
  let mut out := ByteArray.emptyWithCapacity data.size
  let mut last : UInt8 := 0
  let mut count := 0
  for byte in data do
    if byte != last || count == maxRunLength then
      if count >= runPrefixLength then out := out.push (count - runPrefixLength).toUInt8
      count := 0
    if count < runPrefixLength then out := out.push byte
    last := byte
    count := count + 1
  if count >= runPrefixLength then out := out.push (count - runPrefixLength).toUInt8
  return out

/-- Back up by one prefix in the existing order, then stably sort by the new
first half. The existing order already sorts the second half. -/
private def sortStarts (rank order : Array Nat) (width buckets : Nat) : Array Nat := Id.run do
  let mut slots := Array.replicate buckets 0
  for key in rank do
    slots := slots.modify key (· + 1)
  let mut start := 0
  for key in [:buckets] do
    let count := slots.getD key 0
    slots := slots.setIfInBounds key start
    start := start + count
  let mut sorted := Array.replicate rank.size 0
  for pos in order do
    let i := if pos < width then rank.size + pos - width else pos - width
    let key := rank.getD i 0
    let slot := slots.getD key 0
    sorted := sorted.setIfInBounds slot i
    slots := slots.setIfInBounds key (slot + 1)
  return sorted

/-- Sort cyclic rotations by doubling the prefix length on each pass. Once a pass
splits no class, the remaining ties are identical periodic rotations. -/
private def rotations (data : ByteArray) : Array Nat := Id.run do
  let n := data.size
  let mut rank := data.data.map UInt8.toNat
  let mut buckets := UInt8.size
  let mut order := sortStarts rank (Array.range n) 0 buckets
  let mut width := 1
  for _ in [:n.log2 + 1] do
    if width >= n then break
    order := sortStarts rank order width buckets
    let mut next := Array.replicate n 0
    let mut classes := 0
    let mut left := buckets
    let mut right := 0
    for i in order do
      let a := rank.getD i 0
      let b := rank.getD ((i + width) % n) 0
      if a != left || b != right then classes := classes + 1
      next := next.setIfInBounds i (classes - 1)
      left := a
      right := b
    -- Initial byte ranks may have gaps. Subsequent ranks are dense.
    if classes == n || (width > 1 && classes == buckets) then break
    rank := next
    buckets := classes
    width := width * 2
  return order

private def burrowsWheeler (data : ByteArray) : Nat × ByteArray := Id.run do
  let mut row := 0
  let mut column := ByteArray.emptyWithCapacity data.size
  for i in rotations data do
    if i == 0 then row := column.size
    let prev := if i == 0 then data.size - 1 else i - 1
    column := column.push ((data[prev]?).getD 0)
  return (row, column)

private def alphabet (column : ByteArray) : Array UInt8 := Id.run do
  let mut used := Array.replicate UInt8.size false
  for byte in column do
    used := used.setIfInBounds byte.toNat true
  return ((Array.range UInt8.size).filter fun i => used.getD i false).map UInt8.ofNat

/-- RUNA and RUNB stand for one and two copies. Subtract the mandatory
first copy before selecting the zero-based symbol and the remaining pairs. -/
private def runSymbol (n : Nat) : Fin runSymbolCount :=
  ⟨(n - 1) % runSymbolCount, Nat.mod_lt _ (by decide)⟩

private def runTail (n : Nat) : Nat := (n - 1) / runSymbolCount

private theorem runTail_lt (n : Nat) (positive : 0 < n) : runTail n < n := by
  unfold runTail runSymbolCount
  omega

private def readDigit (symbol tail : Nat) : Nat := symbol + 1 + runSymbolCount * tail

private theorem read_run_digit (n : Nat) (positive : 0 < n) :
    readDigit (runSymbol n).val (runTail n) = n := by
  dsimp [readDigit, runSymbol, runTail, runSymbolCount]
  omega

/-- Write run digits least significant first. Zero emits no symbols. -/
private def putRun (out : Array Nat) (n : Nat) : Array Nat :=
  if _positive : 0 < n then putRun (out.push (runSymbol n).val) (runTail n)
  else out
termination_by n
decreasing_by exact runTail_lt n _positive

/-- Decoding the appended run recovers its exact length after any earlier digits. -/
private theorem putRun_spec (out : Array Nat) (n : Nat) :
    (putRun out n).toList.foldr readDigit 0 = out.toList.foldr readDigit n := by
  rw [putRun]
  split
  next h =>
    rw [putRun_spec _ (runTail n), Array.toList_push, List.foldr_append]
    exact congrArg (fun k => out.toList.foldr readDigit k) (read_run_digit n h)
  next h => rw [show n = 0 by omega]
termination_by n
decreasing_by exact runTail_lt n (by assumption)

/-- Rotate the prefix ending at the matching byte while searching for its index.
Index zero accumulates a run. All other indices leave room for both run digits. -/
private def moveToFront (column : ByteArray) (initial : Array UInt8) : Array Nat := Id.run do
  let mut table := initial
  let mut symbols := #[]
  let mut run := 0
  for byte in column do
    if table.getD 0 0 == byte then
      run := run + 1
      continue
    symbols := putRun symbols run
    run := 0
    let mut carry := byte
    for i in [:table.size] do
      let old := table.getD i 0
      table := table.setIfInBounds i carry
      if old == byte then
        symbols := symbols.push (i + 1)
        break
      carry := old
  return (putRun symbols run).push (endOfBlock table.size)

private def writeAlphabet (out : Writer) (table : Array UInt8) : Writer := Id.run do
  let mut groups := Array.replicate alphabetGroupCount 0
  for byte in table do
    let bit := 1 <<< msbShift alphabetGroupSize (byte.toNat % alphabetGroupSize)
    groups := groups.modify (byte.toNat / alphabetGroupSize) (· ||| bit)
  let mut out := out
  for mask in groups do
    out := out.put 1 (if mask == 0 then 0 else 1)
  for mask in groups do
    if mask != 0 then out := out.put alphabetGroupSize mask
  return out

/-- Each unsplit leaf at the shorter width replaces two longer codes with
one. The deficit from a full tree at the longer width counts those leaves. -/
private def shortCodeCount (size width : Nat) : Nat := (1 <<< (width + 1)) - size

/-- Use two identical complete canonical trees, keeping frequent low indices short. -/
private def writeSymbols (out : Writer) (size : Nat) (symbols : Array Nat) : Writer := Id.run do
  let selectors := ceilDiv symbols.size symbolsPerSelector
  let mut out := (out.put tableCountBits minTables).put selectorCountBits selectors
  for _ in [:selectors] do
    out := out.put 1 0
  let width := size.log2
  let short := shortCodeCount size width
  for _ in [:minTables] do
    out := out.put initialLengthBits width
    for i in [:size] do
      if i == short then out := out.put 2 2  -- 10 increases the next code length.
      out := out.put 1 0
  for symbol in symbols do
    if symbol < short then out := out.put width symbol
    else out := out.put (width + 1) (short + symbol)
  return out

private def writeBlock (out : Writer) (data : ByteArray) (crc : UInt32) : Writer :=
  let (row, column) := burrowsWheeler (packRuns data)
  let table := alphabet column
  let symbols := moveToFront column table
  let out := (out.put markerBits blockMarker).put crcBits crc.toNat
  let out := (out.put 1 0).put originBits row
  writeSymbols (writeAlphabet out table) (symbolCount table.size) symbols

#guard blockCRC "123456789".toUTF8 == 0xfc891918
#guard packRuns "aaaaBBBBBccc".toUTF8 == "aaaa\x00BBBB\x01ccc".toUTF8
#guard burrowsWheeler "banana".toUTF8 == (3, "nnbaaa".toUTF8)
#guard [0, 1, 2, 3, 4].map (putRun #[]) == [#[], #[0], #[1], #[0, 0], #[1, 0]]
#guard putRun #[] 5 == #[0, 1]
#guard shortCodeCount 4 2 == 4 && shortCodeCount 5 2 == 3

end Bzip2Encoder

open Bzip2Encoder in
/-- Emit a single bzip2 stream. Even the worst-case expansion of four bytes
to five leaves each 64 KiB input chunk within the 100 kB BZh1 block limit. -/
def bzip2Encode (data : ByteArray) : Except String ByteArray := do
  let mut out : Writer := { bytes := "BZh1".toUTF8 }
  let mut combined : UInt32 := 0
  for start in [0:data.size:inputChunkSize] do
    let block := data.extract start (start + inputChunkSize)
    let crc := blockCRC block
    out := writeBlock out block crc
    combined := combineCRC combined crc
  return ((out.put markerBits endMarker).put crcBits combined.toNat).finish

#guard (bzip2Encode ByteArray.empty).toOption ==
  some (ByteArray.mk #[66, 90, 104, 49, 0x17, 0x72, 0x45, 0x38, 0x50, 0x90, 0, 0, 0, 0])

end Lutils.Compression
