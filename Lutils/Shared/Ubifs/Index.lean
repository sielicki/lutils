-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ubifs.Key

namespace Lutils.Ubifs
open Wire

structure Address where
  leb : Nat
  offset : Nat
  deriving BEq

def Address.readAt (b : ByteArray) (p : Nat) : Result Address := do
  return ⟨← readLE b p .u32, ← readLE b (p + 4) .u32⟩

def Address.encode (a : Address) : Result ByteArray :=
  fields [writeLE .u32 a.leb, writeLE .u32 a.offset]

structure Target where
  address : Address
  length : Nat
  deriving BEq

def Target.readAt (b : ByteArray) (p : Nat) : Result Target := do
  return ⟨← Address.readAt b p, ← readLE b (p + 8) .u32⟩

def Target.encode (t : Target) : Result ByteArray :=
  fields [t.address.encode, writeLE .u32 t.length]

structure Branch where
  target : Target
  key : Key
  digest : ByteArray := ByteArray.empty
  deriving BEq

structure Index where
  level : Nat
  branches : Array Branch
  deriving BEq

/-- An authenticated index stores a digest after every eight-byte simple key.
The digest width is constant throughout the table. -/
structure BranchTable (b : ByteArray) where
  count : Nat
  width : Nat
  lower : 20 ≤ width
  upper : width ≤ 84
  size : 4 + count * width = b.size

theorem BranchTable.bounds {b : ByteArray} (t : BranchTable b) (i : Nat) (hi : i < t.count) :
    4 + i * t.width + 20 ≤ 4 + i * t.width + t.width ∧
    4 + i * t.width + t.width ≤ b.size := by
  have step : (i + 1) * t.width ≤ t.count * t.width := Nat.mul_le_mul_right t.width hi
  rw [Nat.succ_mul] at step
  have lo := t.lower
  have size := t.size
  omega

private def branchTable (b : ByteArray) : Result (BranchTable b) := do
  let count ← readLE b 0 .u16
  if count == 0 then throw .index
  let width := (b.size - 4) / count
  if h : 20 ≤ width ∧ width ≤ 84 ∧ 4 + count * width = b.size then
    return ⟨count, width, h.1, h.2.1, h.2.2⟩
  throw .length

def Index.digestSize (x : Index) : Nat :=
  match x.branches[0]? with
  | some first => first.digest.size
  | none => 0

private def Index.check (x : Index) : Result Unit := do
  if x.level > 512 || x.branches.isEmpty || x.branches.size > 65535 then throw .index
  let width := x.digestSize
  if width > 64 then throw .length
  let mut prev : Option Key := none
  for br in x.branches do
    unless br.key.valid do throw .key
    if br.digest.size != width then throw .length
    if br.target.address.offset % 8 != 0 then throw .alignment
    let kind := if x.level == 0 then br.key.kind else Kind.index
    unless kind.validLength br.target.length do throw .length
    if x.level > 0 && (br.target.length - 28) % (20 + width) != 0 then throw .length
    if let some last := prev then
      unless last.canPrecede br.key do throw .index
    prev := some br.key

def Index.decode (b : ByteArray) : Result Index := do
  let table ← branchTable b
  let level ← readLE b 2 .u16
  let mut branches := #[]
  for i in [:table.count] do
    let p := 4 + i * table.width
    let br : Branch := ⟨← Target.readAt b p, ← Key.readAt b (p + 12),
      b.extract (p + 20) (p + table.width)⟩
    branches := branches.push br
  let x : Index := ⟨level, branches⟩
  x.check
  return x

def Index.encode (x : Index) : Result ByteArray := do
  x.check
  let mut b ← fields [writeLE .u16 x.branches.size, writeLE .u16 x.level]
  for br in x.branches do
    b := b ++ (← br.target.encode) ++ (← br.key.encode) ++ br.digest
  return b

-- One branch to the root inode. No 16-byte key padding in the table.
private def rootBody := ByteArray.mk #[
  1, 0, 0, 0, 9, 0, 0, 0, 8, 0, 0, 0, 160, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]

#guard (Index.decode rootBody).toOption ==
  some ⟨0, #[⟨⟨⟨9, 8⟩, 160⟩, ⟨1, .inode, 0⟩, ByteArray.empty⟩]⟩
#guard (Index.decode (rootBody ++ zeros 32)).toOption.map Index.digestSize == some 32
#guard Index.decode (rootBody.set! 0 0) matches .error .index
#guard Index.decode (rootBody.set! 0 2) matches .error .length
#guard Index.decode (rootBody.set! 3 3) matches .error .index
#guard Index.decode (rootBody.set! 8 7) matches .error .alignment
#guard Index.decode (rootBody.set! 12 159) matches .error .length
#guard Index.decode (rootBody ++ zeros 65) matches .error .length
#guard Index.decode ((rootBody.set! 0 2) ++ rootBody.extract 4 24) matches .error .index
#guard Index.decode ((rootBody.set! 0 2) ++ rootBody.extract 4 24 ++ zeros 1) matches .error .length
#guard Key.canPrecede ⟨1, .dent, 3⟩ ⟨1, .dent, 3⟩
#guard !(Key.canPrecede ⟨2, .inode, 0⟩ ⟨1, .data, 123⟩)

end Lutils.Ubifs
