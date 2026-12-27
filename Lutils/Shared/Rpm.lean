-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
import Lutils.Shared.ProofGuard
import Lutils.Shared.RoundUp

namespace Lutils.Rpm

structure Header where
  data : ByteArray
  index : Nat
  store : Nat
  stop : Nat
  ordered : store ≤ stop
  bounded : stop ≤ data.size

private def word (data : ByteArray) (pos : Nat) : Nat :=
  (data.extract pos (pos + 4)).data.foldl (fun n b => n * 256 + b.toNat) 0

private def parseHeader (data : ByteArray) (offset : Nat) (name : String) : Except String Header := do
  if offset + 16 > data.size then throw "truncated RPM header"
  if word data offset != 0x8eade801 then throw s!"invalid RPM header magic in '{name}'"
  let index := offset + 16
  let store := index + word data (offset + 8) * 16
  let stop := store + word data (offset + 12)
  if bounded : stop ≤ data.size then
    return { data, index, store, stop, ordered := Nat.le_add_right _ _, bounded }
  throw "truncated RPM index or store"

def parse (data : ByteArray) (name : String) : Except String Header := do
  if data.size < 96 || (data.extract 0 4).toList != [0xed, 0xab, 0xee, 0xdb] then
    throw "invalid RPM lead"
  let sig ← parseHeader data 96 name
  -- Only the signature store is padded to an eight-byte boundary.
  parseHeader data (ceilDiv sig.stop 8 * 8) name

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

#guard_proofs Table.entry_bounds

private def Header.locate (h : Header) (tag kind width : Nat) : Except String (Table h width) := do
  for i in [h.index:h.store:16] do
    if word h.data i != tag then continue
    let start := h.store + word h.data (i + 8)
    let count := word h.data (i + 12)
    if word h.data (i + 4) != kind then throw s!"bad RPM tag {tag}"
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

def Header.strings (h : Header) (tag : Nat) : Except String (Array String) := do
  let t ← h.locate tag 8 1
  readStrings h.data t.start h.stop t.count h.bounded

def Header.stringTag (h : Header) (tag : Nat) : Except String String := do
  let t ← h.locate tag 6 1
  if t.count != 1 then throw s!"expected RPM string {tag}"
  let some value := (← readStrings h.data t.start h.stop 1 h.bounded)[0]?
    | throw s!"expected RPM string {tag}"
  return value

def Header.numbers (h : Header) (tag : Nat) : Except String (Array Nat) := do
  let t ← h.locate tag 4 4
  let mut values := #[]
  for i in [:t.count] do values := values.push (word h.data (t.start + i * 4))
  return values

end Lutils.Rpm
