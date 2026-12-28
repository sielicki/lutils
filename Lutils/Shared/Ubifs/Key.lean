-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ubifs.Frame

namespace Lutils.Ubifs
open Wire

/-- Simple key. The slot is zero for an inode, the block number for data,
or the masked name hash for a directory or extended attribute entry. -/
structure Key where
  inum : Nat
  kind : Kind
  slot : Nat
  deriving BEq

def slotLimit := 0x20000000

def Key.valid (k : Key) : Bool :=
  0 < k.inum && k.inum ≤ 0xffffffff && k.slot < slotLimit &&
    match k.kind with
    | .inode => k.slot == 0
    | .data => true
    | .dent | .xent => 3 ≤ k.slot
    | _ => false

def Key.word (k : Key) := k.kind.code * slotLimit + k.slot

/-- The slot cannot carry into the key type. This also covers block 0x1fffffff. -/
theorem Key.word_parts (k : Key) (bound : k.slot < slotLimit) :
    k.word / slotLimit = k.kind.code ∧ k.word % slotLimit = k.slot := by
  unfold Key.word slotLimit at *
  omega

def Key.encode (k : Key) : Result ByteArray := do
  unless k.valid do throw .key
  fields [writeLE .u32 k.inum, writeLE .u32 k.word]

def Key.readAt (bytes : ByteArray) (pos : Nat) : Result Key := do
  let inum ← readLE bytes pos .u32
  let word ← readLE bytes (pos + 4) .u32
  let k : Key := ⟨inum, ← Kind.ofCode (word / slotLimit), word % slotLimit⟩
  unless k.valid do throw .key
  return k

/-- Only leaves reserve the full 16-byte slot. Index branches use eight bytes. -/
def Key.encodeLeaf (k : Key) (kind : Kind) : Result ByteArray := do
  unless k.kind == kind do throw .key
  return (← k.encode) ++ zeros 8

def Key.readLeaf (body : ByteArray) (kind : Kind) : Result Key := do
  let k ← Key.readAt body 0
  unless k.kind == kind do throw .key
  reserved body 8 8
  return k

/-- Equal keys are possible only for colliding entry names. -/
def Key.canPrecede (a b : Key) : Bool :=
  a.inum < b.inum || (a.inum == b.inum &&
    (a.word < b.word || (a.word == b.word && (a.kind == .dent || a.kind == .xent))))

def maskHash (n : Nat) : Nat :=
  let slot := n % slotLimit
  if slot < 3 then slot + 3 else slot

/-- The offsets for dot, dot-dot and end of directory are never hashes. -/
theorem maskHash_range (n : Nat) : 3 ≤ maskHash n ∧ maskHash n < slotLimit := by
  by_cases small : n % slotLimit < 3 <;> simp [maskHash, small] <;> unfold slotLimit at * <;> omega

/-- R5 consumes signed bytes. For a negative byte, subtracting 256 from the
unsigned value changes the shifted terms by 4096 and 16 respectively. -/
def r5Hash (name : ByteArray) : Nat :=
  let step (h : UInt32) (b : UInt8) :=
    let c := b.toUInt32
    let bias : UInt32 := if b < 128 then 0 else 4096 + 16
    (h + (c <<< 4) + (c >>> 4) - bias) * 11
  maskHash (foldBytes step 0 name).toNat

/-- Hash 1 copies up to four bytes into a native word. Model little-endian
writers for this test-only scheme. R5 is independent of writer endianness. -/
def nameHash (scheme : Nat) (name : ByteArray) : Result Nat := do
  match scheme with
  | 0 => return r5Hash name
  | 1 => return maskHash (← readLE (name.extract 0 4 ++ zeros 4) 0 .u32)
  | _ => throw .key

#guard (Key.readAt ⟨#[0x12, 0x34, 0x56, 0x78, 0xff, 0xff, 0xff, 0x3f]⟩ 0).toOption ==
  some ⟨0x78563412, .data, 0x1fffffff⟩
#guard (Key.encode ⟨1, .xent, 3⟩).toOption == some (ByteArray.mk #[1, 0, 0, 0, 3, 0, 0, 0x60])
#guard Key.encode ⟨1, .inode, 1⟩ matches .error .key
#guard Key.encode ⟨1, .dent, 2⟩ matches .error .key
#guard Key.encode ⟨1, .data, slotLimit⟩ matches .error .key
#guard Key.readAt ⟨#[1, 0, 0, 0, 0, 0, 0, 0x80]⟩ 0 matches .error .key
#guard Key.readLeaf ((zeros 16).set! 0 1) .data matches .error .key
#guard Key.readLeaf (((zeros 16).set! 0 1).set! 15 1) .inode matches .error .reserved
#guard r5Hash "a".toUTF8 == 17138
#guard r5Hash ⟨#[255]⟩ == slotLimit - 187
#guard (nameHash 1 ⟨#[0x11, 0x22, 0x33, 0x44, 0x55]⟩).toOption == some 0x04332211
#guard (nameHash 1 ⟨#[1]⟩).toOption == some 4

end Lutils.Ubifs
