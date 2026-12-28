-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.RoundUp
import Lutils.Shared.Ubifs.Key

namespace Lutils.Ubifs
open Wire

def blockSize := Layout.maxBlockBytes
def maxFileSize := slotLimit * blockSize

private def maxCompressionCode := 3

-- Offsets are relative to the node body. Each leaf starts with a padded key.
private def DataOffset.size := Layout.leafKeyBytes
private def DataOffset.compression := DataOffset.size + Width.bytes .u32
private def DataOffset.compressedSize := DataOffset.compression + Width.bytes .u16
private def DataOffset.payload := DataOffset.compressedSize + Width.bytes .u16

private def cipherBlockBytes := 16

/-- Round the compressed length up to a whole number of cipher blocks. -/
private def encryptedSize (size : Nat) : Nat :=
  ceilDiv size cipherBlockBytes * cipherBlockBytes

private theorem encryptedSize_bounds (size : Nat) :
    size ≤ encryptedSize size ∧ encryptedSize size < size + cipherBlockBytes :=
  ceilDiv_bounds size (by decide : 0 < cipherBlockBytes)

structure DataBlock where
  key : Key
  size : Nat
  compression : Nat
  compressedSize : Nat
  bytes : ByteArray
  deriving BEq

/-- A nonzero compressed-size field gives the length before encryption.
The stored bytes then include padding to a complete cipher block. -/
private def DataBlock.check (d : DataBlock) : Result Unit := do
  if d.compression > maxCompressionCode then throw .compression
  if d.size == 0 || d.size > blockSize || d.bytes.isEmpty || d.bytes.size > blockSize then
    throw .length
  let stored := if d.compressedSize == 0 then d.bytes.size else d.compressedSize
  if d.compressedSize != 0 && encryptedSize stored != d.bytes.size then throw .length
  if d.compression == 0 && stored != d.size then throw .length

def DataBlock.encode (d : DataBlock) : Result ByteArray := do
  d.check
  fields [d.key.encodeLeaf .data, writeLE .u32 d.size, writeLE .u16 d.compression,
    writeLE .u16 d.compressedSize, .ok d.bytes]

def DataBlock.decode (b : ByteArray) : Result DataBlock := do
  let d : DataBlock := ⟨← Key.readLeaf b .data, ← readLE b DataOffset.size .u32,
    ← readLE b DataOffset.compression .u16, ← readLE b DataOffset.compressedSize .u16,
    b.extract DataOffset.payload b.size⟩
  d.check
  return d

def DataBlock.fileOffset (d : DataBlock) := d.key.slot * blockSize

/-- A valid block and its decoded length fit the simple-key file address space. -/
theorem DataBlock.end_bound (d : DataBlock) (slot : d.key.slot < slotLimit)
    (size : d.size ≤ blockSize) : d.fileOffset + d.size ≤ maxFileSize := by
  unfold DataBlock.fileOffset maxFileSize
  unfold blockSize Layout.maxBlockBytes at *
  omega

private def entryPaddingBytes := 1
private def fileTypeCount := 7

private def EntryOffset.target := Layout.leafKeyBytes
private def EntryOffset.padding := EntryOffset.target + Width.bytes .u64
private def EntryOffset.fileType := EntryOffset.padding + entryPaddingBytes
private def EntryOffset.nameLength := EntryOffset.fileType + Width.bytes .u8
private def EntryOffset.cookie := EntryOffset.nameLength + Width.bytes .u16
private def EntryOffset.name := EntryOffset.cookie + Width.bytes .u32

structure Entry where
  key : Key
  target : Nat
  fileType : Nat
  cookie : Nat
  name : ByteArray
  deriving BEq

private def Entry.check (e : Entry) : Result Unit := do
  unless e.key.kind == .dent || e.key.kind == .xent do throw .key
  -- Zero targets are journal deletion records.
  if e.fileType ≥ fileTypeCount || e.target ≥ UInt32.size then throw .inode
  if e.name.isEmpty || e.name.size > Layout.maxNameBytes then throw .name
  -- An encrypted directory name may contain arbitrary bytes.
  if e.key.kind == .xent && e.name.data.contains 0 then throw .name

def Entry.encode (e : Entry) : Result ByteArray := do
  e.check
  fields [e.key.encodeLeaf e.key.kind, writeLE .u64 e.target, .ok (zeros entryPaddingBytes),
    writeLE .u8 e.fileType, writeLE .u16 e.name.size, writeLE .u32 e.cookie, .ok (e.name.push 0)]

/-- The name length excludes the required NUL at the end of the body. -/
private def readEntryName (b : ByteArray) : Result ByteArray := do
  let length ← readLE b EntryOffset.nameLength .u16
  let stop := EntryOffset.name + length
  if b.size != stop + 1 || b[stop]? != some 0 then throw .name
  return b.extract EntryOffset.name stop

def Entry.decode (kind : Kind) (b : ByteArray) : Result Entry := do
  let key ← Key.readLeaf b kind
  reserved b EntryOffset.padding entryPaddingBytes
  let name ← readEntryName b
  let e : Entry := ⟨key, ← readLE b EntryOffset.target .u64, ← readLE b EntryOffset.fileType .u8,
    ← readLE b EntryOffset.cookie .u32, name⟩
  e.check
  return e

structure Timestamp where
  seconds : Nat
  nanos : Nat
  deriving BEq

private def timestampCount := 3
private def xattrPaddingBytes := 4
private def inodeTailPaddingBytes := 26
private def inodeFlagsMask := 0x7f
private def nanosPerSecond := 1000000000

private def InodeOffset.creationSequence := Layout.leafKeyBytes
private def InodeOffset.size := InodeOffset.creationSequence + Width.bytes .u64
private def InodeOffset.seconds := InodeOffset.size + Width.bytes .u64
private def InodeOffset.nanos := InodeOffset.seconds + timestampCount * Width.bytes .u64
private def InodeOffset.links := InodeOffset.nanos + timestampCount * Width.bytes .u32
private def InodeOffset.uid := InodeOffset.links + Width.bytes .u32
private def InodeOffset.gid := InodeOffset.uid + Width.bytes .u32
private def InodeOffset.mode := InodeOffset.gid + Width.bytes .u32
private def InodeOffset.flags := InodeOffset.mode + Width.bytes .u32
private def InodeOffset.attachedSize := InodeOffset.flags + Width.bytes .u32
private def InodeOffset.xattrCount := InodeOffset.attachedSize + Width.bytes .u32
private def InodeOffset.xattrSize := InodeOffset.xattrCount + Width.bytes .u32
private def InodeOffset.xattrPadding := InodeOffset.xattrSize + Width.bytes .u32
private def InodeOffset.xattrNames := InodeOffset.xattrPadding + xattrPaddingBytes
private def InodeOffset.compression := InodeOffset.xattrNames + Width.bytes .u32
private def InodeOffset.tailPadding := InodeOffset.compression + Width.bytes .u16
private def InodeOffset.attached := InodeOffset.tailPadding + inodeTailPaddingBytes

structure Inode where
  key : Key
  creationSequence : Nat
  size : Nat
  access : Timestamp
  changed : Timestamp
  modified : Timestamp
  links : Nat
  uid : Nat
  gid : Nat
  mode : Nat
  flags : Nat
  xattrCount : Nat
  xattrSize : Nat
  xattrNames : Nat
  compression : Nat
  attached : ByteArray
  deriving BEq

private def Inode.check (i : Inode) : Result Unit := do
  if i.size > maxFileSize || i.attached.size > blockSize then throw .length
  if i.compression > maxCompressionCode then throw .compression
  if i.flags > inodeFlagsMask then throw .flags
  if [i.access, i.changed, i.modified].any (fun t => t.nanos ≥ nanosPerSecond) then throw .inode

def Inode.encode (i : Inode) : Result ByteArray := do
  i.check
  fields [i.key.encodeLeaf .inode, writeLE .u64 i.creationSequence, writeLE .u64 i.size,
    writeLE .u64 i.access.seconds, writeLE .u64 i.changed.seconds, writeLE .u64 i.modified.seconds,
    writeLE .u32 i.access.nanos, writeLE .u32 i.changed.nanos, writeLE .u32 i.modified.nanos,
    writeLE .u32 i.links, writeLE .u32 i.uid, writeLE .u32 i.gid, writeLE .u32 i.mode,
    writeLE .u32 i.flags, writeLE .u32 i.attached.size, writeLE .u32 i.xattrCount,
    writeLE .u32 i.xattrSize, .ok (zeros xattrPaddingBytes), writeLE .u32 i.xattrNames,
    writeLE .u16 i.compression, .ok (zeros inodeTailPaddingBytes), .ok i.attached]

/-- Seconds and nanoseconds occupy separate arrays, both ordered by access,
change and modification time. -/
private def readTimestamp (b : ByteArray) (index : Nat) : Result Timestamp := do
  let seconds := InodeOffset.seconds + index * Width.bytes .u64
  let nanos := InodeOffset.nanos + index * Width.bytes .u32
  return ⟨← readLE b seconds .u64, ← readLE b nanos .u32⟩

def Inode.decode (b : ByteArray) : Result Inode := do
  let key ← Key.readLeaf b .inode
  let word (p : Nat) := readLE b p .u32
  let length ← word InodeOffset.attachedSize
  if b.size != InodeOffset.attached + length then throw .length
  reserved b InodeOffset.xattrPadding xattrPaddingBytes
  reserved b InodeOffset.tailPadding inodeTailPaddingBytes
  let i : Inode := ⟨key, ← readLE b InodeOffset.creationSequence .u64,
    ← readLE b InodeOffset.size .u64, ← readTimestamp b 0, ← readTimestamp b 1,
    ← readTimestamp b 2, ← word InodeOffset.links, ← word InodeOffset.uid,
    ← word InodeOffset.gid, ← word InodeOffset.mode, ← word InodeOffset.flags,
    ← word InodeOffset.xattrCount, ← word InodeOffset.xattrSize, ← word InodeOffset.xattrNames,
    ← readLE b InodeOffset.compression .u16, b.extract InodeOffset.attached b.size⟩
  i.check
  return i

-- Frame lengths include the common header and the entry name terminator.
#guard headerSize + DataOffset.payload == Layout.fixedSize .data
#guard headerSize + EntryOffset.name + 1 == Layout.fixedSize .dent
#guard headerSize + EntryOffset.name + 1 == Layout.fixedSize .xent
#guard headerSize + InodeOffset.attached == Layout.fixedSize .inode
#guard encryptedSize 16 == 16 && encryptedSize 17 == 32

private def blockBody := ByteArray.mk #[
  64, 0, 0, 0, 2, 0, 0, 0x20, 0, 0, 0, 0, 0, 0, 0, 0,
  3, 0, 0, 0, 0, 0, 0, 0, 97, 98, 99]

#guard (DataBlock.decode blockBody).toOption == some ⟨⟨64, .data, 2⟩, 3, 0, 0, "abc".toUTF8⟩
#guard DataBlock.decode (blockBody.set! 16 4) matches .error .length
#guard DataBlock.decode (blockBody.set! 20 4) matches .error .compression
#guard DataBlock.decode (blockBody.set! 22 3) matches .error .length
#guard (DataBlock.decode ((blockBody.set! 22 3) ++ zeros 13)).toOption.isSome
#guard DataBlock.decode (blockBody.set! 7 0) matches .error .key

private def dentBody := ByteArray.mk #[
  1, 0, 0, 0, 0xf2, 0x42, 0, 0x40, 0, 0, 0, 0, 0, 0, 0, 0,
  64, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 0, 0x44, 0x33, 0x22, 0x11, 97, 0]

#guard (Entry.decode .dent dentBody).toOption ==
  some ⟨⟨1, .dent, 17138⟩, 64, 1, 0x11223344, "a".toUTF8⟩
#guard Entry.decode .xent dentBody matches .error .key
#guard Entry.decode .dent (dentBody.set! 25 7) matches .error .inode
#guard Entry.decode .dent (dentBody.set! 26 2) matches .error .name
#guard Entry.decode .dent (dentBody.set! 33 1) matches .error .name
#guard Entry.decode .xent ((dentBody.set! 7 0x60).set! 32 0) matches .error .name
#guard Entry.decode .dent (dentBody.push 0) matches .error .name

private def inoBody :=
  ((zeros 136).set! 0 1).set! 88 2 ++ "xy".toUTF8

#guard ((Inode.decode inoBody).toOption.map (·.attached)) == some "xy".toUTF8
#guard (Inode.decode ((inoBody.set! 48 23).set! 64 42)).toOption.map (·.modified) == some ⟨23, 42⟩
#guard Inode.decode (inoBody.set! 88 3) matches .error .length
#guard Inode.decode (inoBody.set! 59 0x80) matches .error .inode
#guard Inode.decode (inoBody.set! 100 1) matches .error .reserved
#guard Inode.decode (inoBody.set! 108 4) matches .error .compression
#guard Inode.decode (inoBody.set! 135 1) matches .error .reserved

end Lutils.Ubifs
