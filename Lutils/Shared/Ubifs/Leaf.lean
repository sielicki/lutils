-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ubifs.Key

namespace Lutils.Ubifs
open Wire

def blockSize := 4096
def maxFileSize := slotLimit * blockSize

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
  if d.compression > 3 then throw .compression
  if d.size == 0 || d.size > blockSize || d.bytes.isEmpty || d.bytes.size > blockSize then
    throw .length
  let stored := if d.compressedSize == 0 then d.bytes.size else d.compressedSize
  if d.compressedSize != 0 && (stored + 15) / 16 * 16 != d.bytes.size then throw .length
  if d.compression == 0 && stored != d.size then throw .length

def DataBlock.encode (d : DataBlock) : Result ByteArray := do
  d.check
  fields [d.key.encodeLeaf .data, writeLE .u32 d.size, writeLE .u16 d.compression,
    writeLE .u16 d.compressedSize, .ok d.bytes]

def DataBlock.decode (b : ByteArray) : Result DataBlock := do
  let d : DataBlock := ⟨← Key.readLeaf b .data, ← readLE b 16 .u32, ← readLE b 20 .u16,
    ← readLE b 22 .u16, b.extract 24 b.size⟩
  d.check
  return d

def DataBlock.fileOffset (d : DataBlock) := d.key.slot * blockSize

/-- A valid block and its decoded length fit the simple-key file address space. -/
theorem DataBlock.end_bound (d : DataBlock) (slot : d.key.slot < slotLimit)
    (size : d.size ≤ blockSize) : d.fileOffset + d.size ≤ maxFileSize := by
  unfold DataBlock.fileOffset maxFileSize
  unfold blockSize at *
  omega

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
  if e.fileType ≥ 7 || e.target > 0xffffffff then throw .inode
  if e.name.isEmpty || e.name.size > 255 then throw .name
  -- An encrypted directory name may contain arbitrary bytes.
  if e.key.kind == .xent && e.name.data.contains 0 then throw .name

def Entry.encode (e : Entry) : Result ByteArray := do
  e.check
  fields [e.key.encodeLeaf e.key.kind, writeLE .u64 e.target, .ok (zeros 1),
    writeLE .u8 e.fileType, writeLE .u16 e.name.size, writeLE .u32 e.cookie, .ok (e.name.push 0)]

def Entry.decode (kind : Kind) (b : ByteArray) : Result Entry := do
  let key ← Key.readLeaf b kind
  reserved b 24 1
  let n ← readLE b 26 .u16
  if b.size != 32 + n + 1 || b[32 + n]? != some 0 then throw .name
  let e : Entry := ⟨key, ← readLE b 16 .u64, ← readLE b 25 .u8, ← readLE b 28 .u32,
    b.extract 32 (32 + n)⟩
  e.check
  return e

structure Timestamp where
  seconds : Nat
  nanos : Nat
  deriving BEq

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
  if i.compression > 3 then throw .compression
  if i.flags > 0x7f then throw .flags
  if [i.access, i.changed, i.modified].any (fun t => t.nanos ≥ 1000000000) then throw .inode

def Inode.encode (i : Inode) : Result ByteArray := do
  i.check
  fields [i.key.encodeLeaf .inode, writeLE .u64 i.creationSequence, writeLE .u64 i.size,
    writeLE .u64 i.access.seconds, writeLE .u64 i.changed.seconds, writeLE .u64 i.modified.seconds,
    writeLE .u32 i.access.nanos, writeLE .u32 i.changed.nanos, writeLE .u32 i.modified.nanos,
    writeLE .u32 i.links, writeLE .u32 i.uid, writeLE .u32 i.gid, writeLE .u32 i.mode,
    writeLE .u32 i.flags, writeLE .u32 i.attached.size, writeLE .u32 i.xattrCount,
    writeLE .u32 i.xattrSize, .ok (zeros 4), writeLE .u32 i.xattrNames,
    writeLE .u16 i.compression, .ok (zeros 26), .ok i.attached]

def Inode.decode (b : ByteArray) : Result Inode := do
  let key ← Key.readLeaf b .inode
  let word (p : Nat) := readLE b p .u32
  let stamp (p : Nat) : Result Timestamp := do
    return ⟨← readLE b (32 + p * 8) .u64, ← word (56 + p * 4)⟩
  let n ← word 88
  if b.size != 136 + n then throw .length
  reserved b 100 4
  reserved b 110 26
  let i : Inode := ⟨key, ← readLE b 16 .u64, ← readLE b 24 .u64,
    ← stamp 0, ← stamp 1, ← stamp 2, ← word 68, ← word 72, ← word 76,
    ← word 80, ← word 84, ← word 92, ← word 96, ← word 104, ← readLE b 108 .u16,
    b.extract 136 b.size⟩
  i.check
  return i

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
#guard Inode.decode (inoBody.set! 88 3) matches .error .length
#guard Inode.decode (inoBody.set! 59 0x80) matches .error .inode
#guard Inode.decode (inoBody.set! 100 1) matches .error .reserved
#guard Inode.decode (inoBody.set! 108 4) matches .error .compression
#guard Inode.decode (inoBody.set! 135 1) matches .error .reserved

end Lutils.Ubifs
