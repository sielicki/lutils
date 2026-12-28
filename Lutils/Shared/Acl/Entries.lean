-- SPDX-License-Identifier: Apache-2.0
import Std.Data.HashMap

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

private def baseEntryCount : Nat := 3
private def ownerShift : Nat := 6
private def groupShift : Nat := 3
def permissionMask : Nat := 0o7

def fromMode (mode : Nat) : Entries :=
  [⟨.owner, (mode >>> ownerShift) &&& permissionMask⟩,
   ⟨.owningGroup, (mode >>> groupShift) &&& permissionMask⟩,
   ⟨.other, mode &&& permissionMask⟩]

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
  if table.size > baseEntryCount && !changes.any (·.tag == .mask) then
    ⟨.mask, maskBits entries⟩ :: entries.filter (·.tag != .mask)
  else entries

-- Linux UAPI linux/posix_acl.h and linux/posix_acl_xattr.h.
@[match_pattern] private def ownerCode : Nat := 0x01
@[match_pattern] private def userCode : Nat := 0x02
@[match_pattern] private def owningGroupCode : Nat := 0x04
@[match_pattern] private def groupCode : Nat := 0x08
@[match_pattern] private def maskCode : Nat := 0x10
@[match_pattern] private def otherCode : Nat := 0x20
private def xattrVersion : UInt8 := 2

private def Tag.code : Tag Nat → Nat
  | .owner => ownerCode
  | .user _ => userCode
  | .owningGroup => owningGroupCode
  | .group _ => groupCode
  | .mask => maskCode
  | .other => otherCode

def undefinedId : Nat := 0xffffffff

private def Tag.id : Tag Nat → Nat
  | .user id | .group id => id
  | _ => undefinedId

private def tagOf (code id : Nat) : Option (Tag Nat) :=
  if id == undefinedId then
    match code with
    | ownerCode => some .owner
    | owningGroupCode => some .owningGroup
    | maskCode => some .mask
    | otherCode => some .other
    | _ => none
  else
    match code with
    | userCode => some (.user id)
    | groupCode => some (.group id)
    | _ => none

private def key (entry : Entry Nat) : Nat :=
  entry.tag.code * UInt32.size + entry.tag.id

/-- Linux stores tags in increasing order, with each set of named IDs sorted.
Strict ordering rules out duplicate owners, masks and named entries alike. -/
private def valid (entries : Entries) : Bool := Id.run do
  let mut previous := 0
  for e in entries do
    if e.bits > permissionMask || e.tag.id > undefinedId ||
        tagOf e.tag.code e.tag.id != some e.tag then
      return false
    if key e ≤ previous then return false
    previous := key e
  let has (tag : Tag Nat) := entries.any (·.tag == tag)
  return has .owner && has .owningGroup && has .other &&
    (entries.length == baseEntryCount || has .mask)

def canonical (entries : Entries) : Option Entries :=
  let sorted := entries.mergeSort (fun a b => key a ≤ key b)
  if valid sorted then some sorted else none

private def readId (a b c d : UInt8) : Nat :=
  a.toNat + UInt8.size * (b.toNat + UInt8.size * (c.toNat + UInt8.size * d.toNat))

private def writeId (id : Nat) : List UInt8 :=
  [id.toUInt8, (id / UInt8.size).toUInt8, (id / UInt8.size ^ 2).toUInt8,
   (id / UInt8.size ^ 3).toUInt8]

/-- Even IDs above the signed 32-bit range round trip without sign extension. -/
theorem readId_writeId (id : Nat) (h : id ≤ undefinedId) :
    (match writeId id with
     | [a, b, c, d] => readId a b c d
     | _ => 0) = id := by
  change id % 256 + 256 * (id / 256 % 256 + 256 * (id / 65536 % 256 +
    256 * (id / 16777216 % 256))) = id
  unfold undefinedId at h
  omega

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
  | version :: 0 :: 0 :: 0 :: rest =>
    if version == xattrVersion then readEntries rest [] else none
  | _ => none

def encode (entries : Entries) : Option ByteArray := do
  let sorted ← canonical entries
  let bytes := sorted.flatMap fun e =>
    [e.tag.code.toUInt8, 0, e.bits.toUInt8, 0] ++ writeId e.tag.id
  return ByteArray.mk ([xattrVersion, 0, 0, 0] ++ bytes).toArray

private def sample : Entries :=
  [⟨.owner, 6⟩, ⟨.user 0x81234567, 2⟩, ⟨.owningGroup, 4⟩, ⟨.mask, 6⟩, ⟨.other, 0⟩]

#guard canonical (modify (fromMode 0o640) [⟨.user 0x81234567, 2⟩]) == some sample
#guard (encode sample.reverse).bind decode == some sample
#guard (encode (sample ++ [⟨.mask, 4⟩])).isNone
#guard (encode (sample.filter (·.tag != .mask))).isNone
#guard (decode (ByteArray.mk #[2, 0, 0, 0, 1, 0, 7])).isNone
#guard (decode (ByteArray.mk #[1, 0, 0, 0])).isNone

end Lutils.Acl
