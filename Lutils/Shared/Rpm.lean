-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
import Lutils.Shared.RoundUp

namespace Lutils.Rpm

private def leadBytes : Nat := 96
private def leadMagic : List UInt8 := [0xed, 0xab, 0xee, 0xdb]
private def signatureAlignment : Nat := 8

private def headerMagicAndVersion : Nat := 0x8eade801
private def headerPrefixBytes : Nat := 16
private def indexCountOffset : Nat := 8
private def storeSizeOffset : Nat := 12

private def indexEntryBytes : Nat := 16
private def entryTypeOffset : Nat := 4
private def entryDataOffset : Nat := 8
private def entryCountOffset : Nat := 12

private def int32Type : Nat := 4
private def stringType : Nat := 6
private def stringArrayType : Nat := 8

structure Header where
  data : ByteArray
  index : Nat
  store : Nat
  stop : Nat
  ordered : store ≤ stop
  bounded : stop ≤ data.size

private def wordBytes : Nat := 4
private def byteRadix : Nat := 256

private def word (data : ByteArray) (pos : Nat) : Nat :=
  (data.extract pos (pos + wordBytes)).data.foldl (fun n b => n * byteRadix + b.toNat) 0

private def parseHeader (data : ByteArray) (offset : Nat) (name : String) : Except String Header := do
  let index := offset + headerPrefixBytes
  if index > data.size then throw "truncated RPM header"
  if word data offset != headerMagicAndVersion then throw s!"invalid RPM header magic in '{name}'"
  let store := index + word data (offset + indexCountOffset) * indexEntryBytes
  let stop := store + word data (offset + storeSizeOffset)
  if bounded : stop ≤ data.size then
    return { data, index, store, stop, ordered := Nat.le_add_right _ _, bounded }
  throw "truncated RPM index or store"

def parse (data : ByteArray) (name : String) : Except String Header := do
  if data.size < leadBytes || (data.extract 0 leadMagic.length).toList != leadMagic then
    throw "invalid RPM lead"
  let sig ← parseHeader data leadBytes name
  -- Only the signature store is padded.
  parseHeader data (ceilDiv sig.stop signatureAlignment * signatureAlignment) name

/-- Fixed-width values need their full width. Each string needs at least a terminator. -/
structure Table (h : Header) (width : Nat) where
  start : Nat
  count : Nat
  lower : h.store ≤ start
  upper : start + count * width ≤ h.stop

/-- Every fixed-width slot lies inside the metadata store, before the payload. -/
theorem Table.entry_bounds {h : Header} {width : Nat} (t : Table h width)
    (i : Nat) (hi : i < t.count) :
    h.store ≤ t.start + i * width ∧ t.start + i * width + width ≤ h.stop := by
  have step : (i + 1) * width ≤ t.count * width := Nat.mul_le_mul_right width hi
  rw [Nat.succ_mul] at step
  have lo := t.lower
  have bound := t.upper
  omega

private def Header.locate (h : Header) (tag kind width : Nat) : Except String (Table h width) := do
  for i in [h.index:h.store:indexEntryBytes] do
    if word h.data i != tag then continue
    let start := h.store + word h.data (i + entryDataOffset)
    let count := word h.data (i + entryCountOffset)
    if word h.data (i + entryTypeOffset) != kind then throw s!"bad RPM tag {tag}"
    if fits : start + count * width ≤ h.stop then
      return ⟨start, count, Nat.le_add_right _ _, fits⟩
    throw s!"bad RPM tag {tag}"
  return ⟨h.stop, 0, h.ordered, by simp⟩

private def readStrings (data : ByteArray) (start stop count : Nat) (bounded : stop ≤ data.size) :
    Except String (Array String) := do
  if count == 0 then return #[]
  let mut first := start
  let mut values := #[]
  for hi : i in [start:stop] do
    if data[i]'(Nat.lt_of_lt_of_le hi.2.1 bounded) != 0 then continue
    let some value := String.fromUTF8? (data.extract first i)
      | throw "invalid UTF-8 RPM string"
    values := values.push value
    if values.size == count then return values
    first := i + 1
  throw "unterminated RPM string"

#guard readStrings ⟨#[97, 0, 98, 0]⟩ 0 4 2 (by decide) = .ok #["a", "b"]
#guard readStrings ⟨#[97, 0, 98, 0]⟩ 0 3 2 (by decide) = .error "unterminated RPM string"
#guard readStrings ⟨#[255, 0]⟩ 0 2 1 (by decide) = .error "invalid UTF-8 RPM string"

private def minStringBytes : Nat := 1

def Header.strings (h : Header) (tag : Nat) : Except String (Array String) := do
  let t ← h.locate tag stringArrayType minStringBytes
  readStrings h.data t.start h.stop t.count h.bounded

def Header.stringTag (h : Header) (tag : Nat) : Except String String := do
  let t ← h.locate tag stringType minStringBytes
  if t.count != 1 then throw s!"expected RPM string {tag}"
  let some value := (← readStrings h.data t.start h.stop 1 h.bounded)[0]?
    | throw s!"expected RPM string {tag}"
  return value

def Header.numbers (h : Header) (tag : Nat) : Except String (Array Nat) := do
  let t ← h.locate tag int32Type wordBytes
  let mut values := #[]
  for i in [:t.count] do values := values.push (word h.data (t.start + i * wordBytes))
  return values

end Lutils.Rpm
