-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.LegacySum
import Lutils.Shared.Ubifs.Wire

namespace Lutils.Ubifs
open Wire

inductive Kind where
  | inode | data | dent | xent | truncation | padding | superblock | master
  | reference | index | commitStart | orphan | auth | signature
  deriving BEq, Repr

/-- On-flash node tags. Simple keys also use the first four tags. -/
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

def headerSize := 24
def magic := 0x06101831
private def lastGroupTag := 2
private def crcSeed : UInt32 := 0xffffffff

-- Offsets follow the common header in wire order, starting with the magic.
private def crcOffset := Width.u32.bytes
private def sequenceOffset := crcOffset + Width.u32.bytes
private def lengthOffset := sequenceOffset + Width.u64.bytes
private def kindOffset := lengthOffset + Width.u32.bytes
private def groupOffset := kindOffset + Width.u8.bytes
private def reservedOffset := groupOffset + Width.u8.bytes
private def reservedBytes := headerSize - reservedOffset

namespace Layout

def nodeAlignment := 8
def maxBlockBytes := 4096
def maxNameBytes := 255
def maxCompressionCode := 3
def maxDigestBytes := 64
def maxBranchCount := 0xffff

/-- A simple key has two words. Leaves reserve a wider slot for the key. -/
def simpleKeyBytes := 2 * Width.u32.bytes
def leafKeyBytes := 16

/-- An address holds an eraseblock number and offset. A target adds the node length. -/
def addressBytes := 2 * Width.u32.bytes
def targetBytes := addressBytes + Width.u32.bytes

/-- An index stores a branch count and tree level after the common header. -/
def indexHeaderBytes := headerSize + 2 * Width.u16.bytes

/-- Each index branch stores a target, a simple key and an optional digest. -/
def branchBytes (digestSize : Nat) : Nat :=
  targetBytes + simpleKeyBytes + digestSize

/-- Full index length before alignment, with a uniform digest size across branches. -/
def indexBytes (count digestSize : Nat) : Nat :=
  indexHeaderBytes + count * branchBytes digestSize

/-- Fixed bytes in each frame, including the common header. Directory and
attribute entries always store a trailing NUL after the variable-length name. -/
def fixedSize : Kind → Nat
  | .inode => headerSize + 136
  | .data => headerSize + 24
  | .dent | .xent => headerSize + 32 + 1
  | .truncation => headerSize + 32
  | .padding => headerSize + Width.u32.bytes
  | .superblock => 4096
  | .master => 512
  | .reference => headerSize + 40
  | .index => indexHeaderBytes
  | .commitStart | .orphan => headerSize + Width.u64.bytes
  | .auth => headerSize
  | .signature => headerSize + 40

end Layout

open Layout

/-- Full lengths before alignment. The minimums include a nonempty name, data
block, digest or signature where appropriate. An index has at least one branch. -/
def Kind.validLength (kind : Kind) (n : Nat) : Bool :=
  let fixed := fixedSize kind
  match kind with
  | .inode => fixed ≤ n && n ≤ fixed + maxBlockBytes
  | .data => fixed < n && n ≤ fixed + maxBlockBytes
  | .dent | .xent => fixed < n && n ≤ fixed + maxNameBytes
  | .index => indexBytes 1 0 ≤ n && n ≤ indexBytes maxBranchCount maxDigestBytes
  | .orphan => fixed < n && (n - fixed) % Width.u64.bytes == 0
  | .auth => fixed < n && n ≤ fixed + maxDigestBytes
  | .signature => fixed < n
  | .truncation | .padding | .superblock | .master | .reference | .commitStart => n == fixed

-- Check both ends against literal frame sizes, independently of the layout formulas.
private def checkLengthBounds (kind : Kind) (lo hi : Nat) : Bool :=
  !kind.validLength (lo - 1) && kind.validLength lo &&
    kind.validLength hi && !kind.validLength (hi + 1)

#guard checkLengthBounds .inode 160 4256
#guard checkLengthBounds .data 49 4144
#guard checkLengthBounds .dent 58 312
#guard checkLengthBounds .xent 58 312
#guard checkLengthBounds .index 48 5504968
#guard checkLengthBounds .auth 25 88
#guard !Kind.orphan.validLength 32 && Kind.orphan.validLength 40 && !Kind.orphan.validLength 41
#guard !Kind.signature.validLength 64 && Kind.signature.validLength 65

structure Header where
  crc : Nat
  sequence : Nat
  length : Nat
  kind : Kind
  group : Nat
  deriving BEq

/-- Inspect the common header only. CRC validation requires the whole frame. -/
def Header.readAt (input : ByteArray) (pos : Nat) : Result Header := do
  if pos % nodeAlignment != 0 then throw .alignment
  if pos + headerSize > input.size then throw .truncated
  if (← readLE input pos .u32) != magic then throw .magic
  let kind ← Kind.ofCode (← readLE input (pos + kindOffset) .u8)
  let group ← readLE input (pos + groupOffset) .u8
  if group > lastGroupTag then throw .group
  reserved input (pos + reservedOffset) reservedBytes
  let length ← readLE input (pos + lengthOffset) .u32
  unless kind.validLength length do throw .length
  return ⟨← readLE input (pos + crcOffset) .u32, ← readLE input (pos + sequenceOffset) .u64,
    length, kind, group⟩

/-- Linux seeds the reflected CRC with all ones and omits the final complement. -/
def crc32 (bytes : ByteArray) : Nat := (LegacySum.crc32bUpdate crcSeed bytes).toNat

structure Frame where
  header : Header
  body : ByteArray

/-- Read at an aligned offset in one logical eraseblock. CRC coverage runs
from the sequence number through the end of the declared frame. -/
def Frame.readAt (input : ByteArray) (pos : Nat) : Result Frame :=
  match Header.readAt input pos with
  | .error err => .error err
  | .ok h =>
    if headerSize ≤ h.length ∧ pos + h.length ≤ input.size then
      if crc32 (input.extract (pos + sequenceOffset) (pos + h.length)) = h.crc then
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
  if group > lastGroupTag then throw .group
  let length := headerSize + body.size
  unless kind.validLength length do throw .length
  let covered ← fields [writeLE .u64 sequence, writeLE .u32 length, writeLE .u8 kind.code,
    writeLE .u8 group, .ok (zeros reservedBytes), .ok body]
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
