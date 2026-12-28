-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.RoundUp
import Lutils.Shared.Ubifs.Leaf
import Lutils.Shared.Ubifs.Volume

namespace Lutils.Ubifs
open Wire

structure Orphans where
  commit : Nat
  last : Bool
  inums : Array Nat
  deriving BEq

def lastCommitBit := 0x8000000000000000

def Orphans.word (o : Orphans) : Nat := o.commit + if o.last then lastCommitBit else 0

theorem Orphans.word_parts (o : Orphans) (fits : o.commit < lastCommitBit) :
    o.word % lastCommitBit = o.commit ∧ (lastCommitBit ≤ o.word ↔ o.last = true) := by
  cases last : o.last <;> simp [Orphans.word, last, lastCommitBit] <;>
    unfold lastCommitBit at fits <;> omega

private def Orphans.check (o : Orphans) : Result Unit := do
  -- Inode numbers occupy 64 bits on flash but must fit the simple key.
  if o.commit ≥ lastCommitBit || o.inums.isEmpty ||
      o.inums.any (fun n => n == 0 || n ≥ UInt32.size) then throw .orphan

def Orphans.encode (o : Orphans) : Result ByteArray := do
  o.check
  let mut bytes ← writeLE .u64 o.word
  for n in o.inums do bytes := bytes ++ (← writeLE .u64 n)
  return bytes

-- A commit word followed by at least one whole inode number.
private def orphanWordBytes := Width.u64.bytes

def Orphans.decode (b : ByteArray) : Result Orphans := do
  if b.size < 2 * orphanWordBytes || b.size % orphanWordBytes != 0 then throw .length
  let word ← readLE b 0 .u64
  let mut inums := #[]
  for p in [orphanWordBytes:b.size:orphanWordBytes] do
    inums := inums.push (← readLE b p .u64)
  let o : Orphans := ⟨word % lastCommitBit, decide (lastCommitBit ≤ word), inums⟩
  o.check
  return o

/-- The entry key distinguishes directory entries from extended attributes.
Authentication and signature bytes are opaque, without a verification claim. -/
inductive Payload where
  | inode (value : Inode)
  | data (value : DataBlock)
  | entry (value : Entry)
  | truncation (inum oldSize newSize : Nat)
  | padding (unused : Nat)
  | superblock (value : Superblock)
  | master (value : Master)
  | reference (start : Address) (head : Nat)
  | index (value : Index)
  | commitStart (commit : Nat)
  | orphan (value : Orphans)
  | auth (hmac : ByteArray)
  | signature (pkcs7 : ByteArray)
  deriving BEq

def Payload.kind : Payload → Kind
  | .inode _ => .inode
  | .data _ => .data
  | .entry e => e.key.kind
  | .truncation _ _ _ => .truncation
  | .padding _ => .padding
  | .superblock _ => .superblock
  | .master _ => .master
  | .reference _ _ => .reference
  | .index _ => .index
  | .commitStart _ => .commitStart
  | .orphan _ => .orphan
  | .auth _ => .auth
  | .signature _ => .signature

-- Payload offsets exclude the common frame header.
private def fixedPayloadBytes (kind : Kind) : Nat := Layout.fixedSize kind - headerSize

-- A truncation ends with two file sizes. Only the inode number precedes the gap.
private def oldSizeOffset := fixedPayloadBytes .truncation - 2 * Width.u64.bytes
private def newSizeOffset := oldSizeOffset + Width.u64.bytes
private def truncReservedBytes := oldSizeOffset - Width.u32.bytes

-- The journal head follows the address and precedes the reserved tail.
private def referenceReservedOffset := Layout.addressBytes + Width.u32.bytes
private def referenceReservedBytes := fixedPayloadBytes .reference - referenceReservedOffset

-- A signature starts with the type and byte count, then a reserved area.
private def pkcs7Type := 1
private def signatureReservedOffset := 2 * Width.u32.bytes
private def signatureDataOffset := fixedPayloadBytes .signature
private def signatureReservedBytes := signatureDataOffset - signatureReservedOffset

private def Payload.encode : Payload → Result ByteArray
  | .inode i => i.encode
  | .data d => d.encode
  | .entry e => e.encode
  | .truncation inum oldSize newSize =>
    fields [writeLE .u32 inum, .ok (zeros truncReservedBytes), writeLE .u64 oldSize,
      writeLE .u64 newSize]
  | .padding unused => writeLE .u32 unused
  | .superblock s => s.encode
  | .master m => m.encode
  | .reference start head =>
    fields [start.encode, writeLE .u32 head, .ok (zeros referenceReservedBytes)]
  | .index x => x.encode
  | .commitStart commit => writeLE .u64 commit
  | .orphan o => o.encode
  | .auth hmac => .ok hmac
  | .signature sig =>
    fields [writeLE .u32 pkcs7Type, writeLE .u32 sig.size, .ok (zeros signatureReservedBytes),
      .ok sig]

private def Payload.decode (kind : Kind) (b : ByteArray) : Result Payload := do
  match kind with
  | .inode => return .inode (← Inode.decode b)
  | .data => return .data (← DataBlock.decode b)
  | .dent | .xent => return .entry (← Entry.decode kind b)
  | .truncation =>
    reserved b Width.u32.bytes truncReservedBytes
    return .truncation (← readLE b 0 .u32) (← readLE b oldSizeOffset .u64)
      (← readLE b newSizeOffset .u64)
  | .padding => return .padding (← readLE b 0 .u32)
  | .superblock => return .superblock (← Superblock.decode b)
  | .master => return .master (← Master.decode b)
  | .reference =>
    reserved b referenceReservedOffset referenceReservedBytes
    return .reference (← Address.readAt b 0) (← readLE b Layout.addressBytes .u32)
  | .index => return .index (← Index.decode b)
  | .commitStart => return .commitStart (← readLE b 0 .u64)
  | .orphan => return .orphan (← Orphans.decode b)
  | .auth => return .auth b
  | .signature =>
    if (← readLE b 0 .u32) != pkcs7Type ||
        (← readLE b Width.u32.bytes .u32) + signatureDataOffset != b.size then throw .signature
    reserved b signatureReservedOffset signatureReservedBytes
    return .signature (b.extract signatureDataOffset b.size)

structure Node where
  sequence : Nat
  group : Nat
  payload : Payload
  deriving BEq

-- One data head plus the base and garbage collection heads.
private def journalHeadCount := 3

private def Node.check (node : Node) : Result Unit := do
  match node.payload with
  | .truncation inum oldSize newSize =>
    if inum == 0 || oldSize > maxFileSize || newSize ≥ oldSize then throw .truncation
  | .reference start head =>
    if start.offset % Layout.nodeAlignment != 0 || head ≥ journalHeadCount then throw .reference
  | .padding unused =>
    if (Layout.fixedSize .padding + unused) % Layout.nodeAlignment != 0 then throw .alignment
    if node.sequence != 0 || node.group != 0 then throw .reserved
  | _ => pure ()

/-- Emit exactly the common header and payload, excluding alignment gaps and
the bytes skipped by a padding node. Length, type and CRC are derived. -/
def Node.encode (node : Node) : Result ByteArray := do
  node.check
  Frame.encode node.payload.kind node.sequence node.group (← node.payload.encode)

private def decodeFrame (f : Frame) : Result Node := do
  let n : Node := ⟨f.header.sequence, f.header.group, ← Payload.decode f.header.kind f.body⟩
  n.check
  return n

/-- Decode exactly one node. Use readAt for an offset within a larger buffer. -/
def Node.decode (bytes : ByteArray) : Result Node := do
  let f ← Frame.readAt bytes 0
  if bytes.size != f.header.length then throw .length
  decodeFrame f

def align8 (n : Nat) := ceilDiv n Layout.nodeAlignment * Layout.nodeAlignment

theorem align8_bounds (n : Nat) : n ≤ align8 n ∧ align8 n < n + 8 ∧ align8 n % 8 = 0 := by
  have bounds := ceilDiv_bounds n (d := 8) (by decide)
  exact ⟨bounds.1, bounds.2, Nat.mul_mod_left (ceilDiv n 8) 8⟩

/-- A complete node and a cursor ready for the next aligned read. -/
structure Located (bytes : ByteArray) (pos : Nat) where
  node : Node
  length : Nat
  nextOffset : Nat
  positive : 0 < length
  covers : pos + length ≤ nextOffset
  aligned : nextOffset % 8 = 0
  bounded : nextOffset ≤ bytes.size

theorem Located.progress {bytes : ByteArray} {pos : Nat} (item : Located bytes pos) :
    bytes.size - item.nextOffset < bytes.size - pos := by
  have := item.positive
  have := item.covers
  have := item.bounded
  omega

private def Payload.nextOffset (payload : Payload) (pos len : Nat) : Nat :=
  match payload with
  | .padding unused => pos + len + unused
  | _ => pos + align8 len

/-- The input begins at the start of a logical eraseblock. A padding node
skips its external pad length. Gaps after ordinary nodes have arbitrary contents. -/
def Node.readAt (bytes : ByteArray) (pos : Nat) : Result (Located bytes pos) := do
  let f ← Frame.readAt bytes pos
  let n ← decodeFrame f
  let len := f.header.length
  let stop := n.payload.nextOffset pos len
  if h : 0 < len ∧ pos + len ≤ stop ∧ stop % Layout.nodeAlignment = 0 ∧ stop ≤ bytes.size then
    return ⟨n, len, stop, h.1, h.2.1, h.2.2.1, h.2.2.2⟩
  throw .truncated

private def orphanBody := ByteArray.mk #[
  5, 0, 0, 0, 0, 0, 0, 0x80, 64, 0, 0, 0, 0, 0, 0, 0, 65, 0, 0, 0, 0, 0, 0, 0]

#guard (Orphans.decode orphanBody).toOption == some ⟨5, true, #[64, 65]⟩
#guard Orphans.decode (orphanBody.push 0) matches .error .length
#guard Orphans.decode (orphanBody.set! 12 1) matches .error .orphan
#guard Orphans.encode ⟨lastCommitBit, false, #[1]⟩ matches .error .orphan
#guard Orphans.encode ⟨0, false, #[]⟩ matches .error .orphan

#guard (Payload.encode (.signature "x".toUTF8)).toOption ==
  some (ByteArray.mk #[1, 0, 0, 0, 1, 0, 0, 0] ++ zeros 32 ++ "x".toUTF8)

private def roundTrip (p : Payload) (sequence : Nat := 7) : Bool :=
  let n : Node := ⟨sequence, 0, p⟩
  (n.encode.bind Node.decode).toOption == some n

#guard roundTrip (.inode ⟨⟨1, .inode, 0⟩, 6, 160, ⟨1, 2⟩, ⟨3, 4⟩, ⟨5, 6⟩,
  2, 1000, 1001, 0o40755, 1, 3, 4, 5, 1, ByteArray.empty⟩)
#guard roundTrip (.data ⟨⟨64, .data, 2⟩, 4096, 3, 0, "opaque".toUTF8⟩)
#guard roundTrip (.entry ⟨⟨1, .dent, 17138⟩, 0, 1, 0, "a".toUTF8⟩)
#guard roundTrip (.entry ⟨⟨64, .xent, 17138⟩, 65, 0, 0, "a".toUTF8⟩)
#guard roundTrip (.truncation 64 4097 0)
#guard roundTrip (.padding 4) 0
#guard roundTrip (.reference ⟨9, 2048⟩ 2)
#guard roundTrip (.index ⟨1, #[⟨⟨⟨11, 8⟩, 80⟩, ⟨1, .inode, 0⟩, zeros 32⟩]⟩)
#guard roundTrip (.commitStart 4)
#guard roundTrip (.orphan ⟨4, true, #[64, 65]⟩)
#guard roundTrip (.auth (zeros 64))
#guard roundTrip (.signature "opaque".toUTF8)
#guard Node.encode ⟨3, 0, .truncation 64 4 4⟩ matches .error .truncation
#guard Node.encode ⟨3, 0, .reference ⟨8, 0⟩ 3⟩ matches .error .reference
#guard Node.encode ⟨0, 0, .padding 0⟩ matches .error .alignment
#guard Node.encode ⟨3, 0, .auth (zeros 65)⟩ matches .error .length
#guard ((Frame.encode .signature 7 0 (zeros 41)).bind Node.decode) matches .error .signature
#guard ((Frame.encode .truncation 7 0 (zeros 32)).bind Node.decode) matches .error .truncation

#guard match Node.encode ⟨0, 0, .padding 12⟩ with
  | .ok b =>
    (Node.readAt b 0).toOption.isNone &&
    (Node.readAt (b ++ zeros 12) 0).toOption.map (·.nextOffset) == some 40 &&
    (Node.decode (b ++ zeros 12)).toOption.isNone
  | _ => false

#guard match Node.encode ⟨7, 0, .data ⟨⟨64, .data, 2⟩, 1, 0, 0, "x".toUTF8⟩⟩ with
  | .ok b => (Node.readAt (b ++ "ignored".toUTF8) 0).toOption.map (·.nextOffset) == some 56
  | _ => false

end Lutils.Ubifs
