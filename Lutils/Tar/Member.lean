-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.ProofGuard
import Lutils.Tar.Path

namespace Lutils.Tar

/-- A zero mask preserves ordinary permissions. Special bits never reach chmod. -/
def permissions (mode mask : Nat) : Nat :=
  (mode &&& (0o777 ^^^ mask)) &&& 0o777

theorem permissions_bit (mode mask i : Nat) :
    (permissions mode mask).testBit i =
      (mode.testBit i && !mask.testBit i && (0o777 : Nat).testBit i) := by
  cases h : (0o777 : Nat).testBit i <;> cases m : mask.testBit i <;> simp [permissions, h, m]

theorem permissions_bound (mode mask : Nat) : permissions mode mask ≤ 0o777 :=
  Nat.and_le_right

#guard_proofs permissions_bit, permissions_bound
#guard permissions 0o6755 0o027 == 0o750
#guard permissions 0o7777 0 == 0o777

structure Metadata where
  mode : Fin 0o1000
  modified : Option UInt64

def metadata (mode mask : Nat) (modified : Option UInt64) : Metadata :=
  ⟨⟨permissions mode mask, Nat.lt_succ_of_le (permissions_bound mode mask)⟩, modified⟩

/-- Only files and newly created directories receive final metadata. -/
inductive Operation where
  | file (contents : ByteArray) (attrs : Metadata)
  | hardLink (source : MemberPath)
  | symlink (target : NameText)
  | directory
  | finishDirectory (attrs : Metadata)

@[extern "lu_tar_member"] private opaque installRaw (name source : @& Array String)
    (target : @& String) (contents : @& ByteArray) (mode : UInt32) (mtime : UInt64)
    (restore : Bool) (kind : UInt8) : IO Bool

/-- Tar and unzip share descriptor-relative, no-follow, exclusive creation.
Only directory creation can return true, requesting delayed finalization. -/
def install (name : MemberPath) (op : Operation) : IO Bool :=
  let path := name.parts.toArray
  let withMetadata (kind : UInt8) (bytes : ByteArray) (attrs : Metadata) :=
    installRaw path #[] "" bytes attrs.mode.val.toUInt32 (attrs.modified.getD 0)
      attrs.modified.isSome kind
  match op with
  | .file bytes attrs => withMetadata 0 bytes attrs
  | .hardLink source => installRaw path source.parts.toArray "" .empty 0 0 false 1
  | .symlink target => installRaw path #[] target.text .empty 0 0 false 2
  | .directory => installRaw path #[] "" .empty 0 0 false 3
  | .finishDirectory attrs => withMetadata 4 .empty attrs

end Lutils.Tar
