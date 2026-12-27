-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.LegacySum
import Lutils.Shared.Ubifs.Wire

namespace Lutils.Ubifs
open Wire

inductive Kind where
  | inode | data | dent | xent | truncation | padding | superblock | master
  | reference | index | commitStart | orphan | auth | signature
  deriving BEq, Repr

def Kind.code : Kind → Nat
  | .inode => 0
  | .data => 1
  | .dent => 2
  | .xent => 3
  | .truncation => 4
  | .padding => 5
  | .superblock => 6
  | .master => 7
  | .reference => 8
  | .index => 9
  | .commitStart => 10
  | .orphan => 11
  | .auth => 12
  | .signature => 13

def Kind.ofCode (n : Nat) : Result Kind :=
  match [Kind.inode, .data, .dent, .xent, .truncation, .padding, .superblock, .master,
    .reference, .index, .commitStart, .orphan, .auth, .signature][n]? with
  | some kind => .ok kind
  | none => .error .kind

theorem Kind.ofCode_code (k : Kind) : Kind.ofCode k.code = .ok k := by
  cases k <;> rfl

/-- Full lengths before alignment. The minimums include a nonempty name, data
block, digest or signature where appropriate. An index has at least one branch. -/
def Kind.validLength (kind : Kind) (n : Nat) : Bool :=
  match kind with
  | .inode => 160 ≤ n && n ≤ 4256
  | .data => 48 < n && n ≤ 4144
  | .dent | .xent => 58 ≤ n && n ≤ 312
  | .truncation => n == 56
  | .padding => n == 28
  | .superblock => n == 4096
  | .master => n == 512
  | .reference => n == 64
  | .index => 48 ≤ n && n ≤ 28 + 65535 * 84
  | .commitStart => n == 32
  | .orphan => 40 ≤ n && n % 8 == 0
  | .auth => 24 < n && n ≤ 88
  | .signature => 64 < n

def headerSize := 24
def magic := 0x06101831

structure Header where
  crc : Nat
  sequence : Nat
  length : Nat
  kind : Kind
  group : Nat
  deriving BEq

/-- Inspect the common header only. CRC validation requires the whole frame. -/
def Header.readAt (input : ByteArray) (pos : Nat) : Result Header := do
  if pos % 8 != 0 then throw .alignment
  if pos + headerSize > input.size then throw .truncated
  if (← readLE input pos .u32) != magic then throw .magic
  let kind ← Kind.ofCode (← readLE input (pos + 20) .u8)
  let group ← readLE input (pos + 21) .u8
  if group > 2 then throw .group
  reserved input (pos + 22) 2
  let length ← readLE input (pos + 16) .u32
  unless kind.validLength length do throw .length
  return ⟨← readLE input (pos + 4) .u32, ← readLE input (pos + 8) .u64, length, kind, group⟩

/-- Linux seeds the reflected CRC with all ones and omits the final complement. -/
def crc32 (bytes : ByteArray) : Nat := (LegacySum.crc32bUpdate 0xffffffff bytes).toNat

structure Frame where
  header : Header
  body : ByteArray

/-- Read at an aligned offset in one logical eraseblock. Neither magic and CRC
nor the gap before the next node participate in the CRC. -/
def Frame.readAt (input : ByteArray) (pos : Nat) : Result Frame :=
  match Header.readAt input pos with
  | .error err => .error err
  | .ok h =>
    if headerSize ≤ h.length ∧ pos + h.length ≤ input.size then
      if crc32 (input.extract (pos + 8) (pos + h.length)) = h.crc then
        .ok ⟨h, input.extract (pos + headerSize) (pos + h.length)⟩
      else .error .checksum
    else .error .truncated

/-- Every accepted frame fits, exposes exactly its body and passes the CRC
over the declared byte range, even in a buffer containing several nodes. -/
theorem Frame.readAt_valid {input : ByteArray} {pos : Nat} {f : Frame}
    (h : Frame.readAt input pos = .ok f) :
    pos + f.header.length ≤ input.size ∧
    headerSize + f.body.size = f.header.length ∧
    crc32 (input.extract (pos + 8) (pos + f.header.length)) = f.header.crc := by
  unfold Frame.readAt at h
  split at h
  · contradiction
  · split at h
    · rename_i fits
      split at h
      · rename_i valid
        cases h
        refine ⟨fits.2, ?_, valid⟩
        simp only [ByteArray.size_extract]
        omega
      · contradiction
    · contradiction

/-- Encode one raw frame. Only the payload codec interprets the body. -/
def Frame.encode (kind : Kind) (sequence group : Nat) (body : ByteArray) :
    Result ByteArray := do
  if group > 2 then throw .group
  let length := headerSize + body.size
  unless kind.validLength length do throw .length
  let covered ← fields [writeLE .u64 sequence, writeLE .u32 length, writeLE .u8 kind.code,
    writeLE .u8 group, .ok (zeros 2), .ok body]
  fields [writeLE .u32 magic, writeLE .u32 (crc32 covered), .ok covered]

#guard crc32 "123456789".toUTF8 == 0x340bc6d9

-- Independently laid out commit-start node. The sequence drives the CRC state
-- to zero after eight bytes. The next eight leave 0x96cb8232 before the body.
private def commitFrame := ByteArray.mk #[
  0x31, 0x18, 0x10, 0x06, 0xb0, 0x29, 0x60, 0x3d,
  0xff, 0xff, 0xff, 0xff, 0, 0, 0, 0,
  32, 0, 0, 0, 10, 0, 0, 0, 0x32, 0x82, 0xcb, 0x97, 0, 0, 0, 0]

#guard (Frame.encode .commitStart 0xffffffff 0 ⟨#[0x32, 0x82, 0xcb, 0x97, 0, 0, 0, 0]⟩).toOption
  == some commitFrame
#guard ((Frame.readAt (zeros 8 ++ commitFrame ++ zeros 12) 8).toOption.map (·.header)) ==
  some ⟨0x3d6029b0, 0xffffffff, 32, .commitStart, 0⟩
#guard Frame.readAt commitFrame 1 matches .error .alignment
#guard Frame.readAt (commitFrame.extract 0 23) 0 matches .error .truncated
#guard Frame.readAt (commitFrame.extract 0 31) 0 matches .error .truncated
#guard Frame.readAt (commitFrame.set! 0 0) 0 matches .error .magic
#guard Frame.readAt (commitFrame.set! 4 0) 0 matches .error .checksum
#guard Frame.readAt (commitFrame.set! 8 0) 0 matches .error .checksum
#guard Frame.readAt (commitFrame.set! 16 33) 0 matches .error .length
#guard Frame.readAt (commitFrame.set! 20 14) 0 matches .error .kind
#guard Frame.readAt (commitFrame.set! 21 3) 0 matches .error .group
#guard Frame.readAt (commitFrame.set! 23 1) 0 matches .error .reserved
#guard Frame.readAt (commitFrame.set! 31 1) 0 matches .error .checksum
#guard Frame.encode .commitStart (2 ^ 64) 0 (zeros 8) matches .error .overflow
#guard Frame.encode .padding 0 0 (zeros 8) matches .error .length

end Lutils.Ubifs
