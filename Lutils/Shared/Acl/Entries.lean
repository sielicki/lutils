-- SPDX-License-Identifier: Apache-2.0
import Std.Data.HashMap
import Lutils.Shared.ProofGuard

namespace Lutils.Acl

/-- Qualifiers are names while parsing text and numeric IDs on disk. -/
inductive Tag (α : Type) where
  | owner
  | user (id : α)
  | owningGroup
  | group (id : α)
  | mask
  | other
  deriving BEq, Hashable, DecidableEq

structure Entry (α : Type) where
  tag : Tag α
  bits : Nat
  deriving BEq, DecidableEq

abbrev Entries := List (Entry Nat)

def Tag.masked : Tag α → Bool
  | .user _ | .owningGroup | .group _ => true
  | _ => false

def Tag.base : Tag α → Bool
  | .owner | .owningGroup | .other => true
  | _ => false

def fromMode (mode : Nat) : Entries :=
  [⟨.owner, (mode >>> 6) &&& 7⟩, ⟨.owningGroup, (mode >>> 3) &&& 7⟩, ⟨.other, mode &&& 7⟩]

/-- The group class includes the owning group and all named users and groups. -/
def maskBits (entries : Entries) : Nat :=
  entries.foldr (fun e bits => if e.tag.masked then e.bits ||| bits else bits) 0

theorem maskBits_iff (entries : Entries) (bit : Nat) :
    (maskBits entries).testBit bit = true ↔
      ∃ e ∈ entries, e.tag.masked = true ∧ e.bits.testBit bit = true := by
  unfold maskBits
  induction entries with
  | nil => simp
  | cons e rest ih => cases h : e.tag.masked <;> simp [h, ih]

/-- Updates replace entries by tag and numeric qualifier. Recompute an existing
mask too, unless this edit supplies it explicitly. -/
def modify (current changes : Entries) : Entries :=
  let table : Std.HashMap (Tag Nat) Nat := (current ++ changes).foldl (fun m e => m.insert e.tag e.bits)
    {}
  let entries : Entries := table.toList.map fun (tag, bits) => ⟨tag, bits⟩
  if table.size > 3 && !changes.any (·.tag == .mask) then
    ⟨.mask, maskBits entries⟩ :: entries.filter (·.tag != .mask)
  else entries

-- Linux UAPI linux/posix_acl.h and linux/posix_acl_xattr.h.
private def Tag.code : Tag Nat → Nat
  | .owner => 1
  | .user _ => 2
  | .owningGroup => 4
  | .group _ => 8
  | .mask => 16
  | .other => 32

def undefinedId : Nat := 0xffffffff

private def Tag.id : Tag Nat → Nat
  | .user id | .group id => id
  | _ => undefinedId

private def tagOf (code id : Nat) : Option (Tag Nat) :=
  if id == undefinedId then
    match code with
    | 1 => some .owner
    | 4 => some .owningGroup
    | 16 => some .mask
    | 32 => some .other
    | _ => none
  else
    match code with
    | 2 => some (.user id)
    | 8 => some (.group id)
    | _ => none

private def key (entry : Entry Nat) : Nat :=
  entry.tag.code * 0x100000000 + entry.tag.id

/-- Linux stores tags in increasing order, with each set of named IDs sorted.
Strict ordering rules out duplicate owners, masks and named entries alike. -/
private def valid (entries : Entries) : Bool := Id.run do
  let mut previous := 0
  for e in entries do
    if e.bits > 7 || e.tag.id > undefinedId || tagOf e.tag.code e.tag.id != some e.tag then
      return false
    if key e ≤ previous then return false
    previous := key e
  let has (tag : Tag Nat) := entries.any (·.tag == tag)
  return has .owner && has .owningGroup && has .other && (entries.length == 3 || has .mask)

def canonical (entries : Entries) : Option Entries :=
  let sorted := entries.mergeSort (fun a b => key a ≤ key b)
  if valid sorted then some sorted else none

private def readId (a b c d : UInt8) : Nat :=
  a.toNat + 256 * (b.toNat + 256 * (c.toNat + 256 * d.toNat))

private def writeId (id : Nat) : List UInt8 :=
  [id.toUInt8, (id / 256).toUInt8, (id / 65536).toUInt8, (id / 16777216).toUInt8]

/-- Even IDs above the signed 32-bit range round trip without sign extension. -/
theorem readId_writeId (id : Nat) (h : id ≤ undefinedId) :
    (match writeId id with
     | [a, b, c, d] => readId a b c d
     | _ => 0) = id := by
  change id % 256 + 256 * (id / 256 % 256 + 256 * (id / 65536 % 256 +
    256 * (id / 16777216 % 256))) = id
  unfold undefinedId at h
  omega

#guard_proofs maskBits_iff, readId_writeId

private def readEntries : List UInt8 → Entries → Option Entries
  | [], acc =>
    let entries := acc.reverse
    if valid entries then some entries else none
  | code :: 0 :: bits :: 0 :: a :: b :: c :: d :: rest, acc => do
    let tag ← tagOf code.toNat (readId a b c d)
    readEntries rest (⟨tag, bits.toNat⟩ :: acc)
  | _, _ => none

def decode (data : ByteArray) : Option Entries :=
  match data.data.toList with
  | 2 :: 0 :: 0 :: 0 :: rest => readEntries rest []
  | _ => none

def encode (entries : Entries) : Option ByteArray := do
  let sorted ← canonical entries
  let bytes := sorted.flatMap fun e =>
    [e.tag.code.toUInt8, 0, e.bits.toUInt8, 0] ++ writeId e.tag.id
  return ByteArray.mk ([2, 0, 0, 0] ++ bytes).toArray

private def sample : Entries :=
  [⟨.owner, 6⟩, ⟨.user 0x81234567, 2⟩, ⟨.owningGroup, 4⟩, ⟨.mask, 6⟩, ⟨.other, 0⟩]

#guard canonical (modify (fromMode 0o640) [⟨.user 0x81234567, 2⟩]) == some sample
#guard (encode sample.reverse).bind decode == some sample
#guard (encode (sample ++ [⟨.mask, 4⟩])).isNone
#guard (encode (sample.filter (·.tag != .mask))).isNone
#guard (decode (ByteArray.mk #[2, 0, 0, 0, 1, 0, 7])).isNone
#guard (decode (ByteArray.mk #[1, 0, 0, 0])).isNone

end Lutils.Acl
