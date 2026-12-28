-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Accounts

namespace Lutils.Posix

/-- An all-ones UID or GID tells chown to leave that field unchanged. -/
def chownUnchangedId : UInt32 := (UInt32.size - 1).toUInt32

private def maxOwnerDigits : Nat := 10

-- Discard leading zeros before bounding the decimal conversion. An oversized
-- number still falls back to a name lookup, just like a non-numeric name.
def ownerNumber? (raw : String) : Option Nat := do
  guard (!raw.isEmpty)
  let digits := (raw.dropWhile (· == '0')).copy
  if digits.isEmpty then return 0
  guard (digits.utf8ByteSize ≤ maxOwnerDigits)
  digits.toNat?

def numericId? (raw : String) : Option UInt32 :=
  match ownerNumber? raw with
  | none => none
  | some n => if n < chownUnchangedId.toNat then some n.toUInt32 else none

/-- Numeric IDs cannot wrap or encode the sentinel for an unchanged field. -/
theorem numericId_iff (raw : String) (id : UInt32) :
    numericId? raw = some id ↔
      ownerNumber? raw = some id.toNat ∧ id.toNat < chownUnchangedId.toNat := by
  unfold numericId?
  cases ownerNumber? raw with
  | none => simp
  | some n =>
    by_cases fits : n < chownUnchangedId.toNat
    · have exactId : n.toUInt32.toNat = n :=
        Nat.mod_eq_of_lt (Nat.lt_trans fits chownUnchangedId.toNat_lt)
      simp only [ite_eq_left fits, Option.some.injEq, ← UInt32.toNat_inj, exactId]
      omega
    · simp [fits]
      omega

#guard numericId? "" == none
#guard numericId? "000" == some 0
#guard numericId? "00000000000000000001" == some 1
#guard numericId? "+12" == none
#guard numericId? "2a" == none
#guard numericId? "4294967294" == some 4294967294
#guard numericId? "4294967295" == none
#guard numericId? "4294967296" == none
#guard numericId? "12345678901" == none

private def resolveId (lookup : String → IO UInt32) (name : String) : IO UInt32 := do
  if name.isEmpty then return chownUnchangedId
  if let some id := numericId? name then return id
  lookup name

@[extern "lu_chown"] private opaque chown (path : @& String) (uid gid : UInt32) : IO Unit

def setOwner (path user group : String) : IO Unit := do
  let uid ← resolveId userId user
  let gid ← resolveId groupId group
  chown path uid gid

end Lutils.Posix
