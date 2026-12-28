-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ubifs.Index

namespace Lutils.Ubifs
open Wire

/-- Counts and sizes as stored in the superblock. journalHeads counts data
heads only. Linux adds two internal heads to this number. -/
structure Geometry where
  minIO : Nat
  lebSize : Nat
  lebCount : Nat
  maxLebCount : Nat
  maxBudBytes : Nat
  logLebs : Nat
  lptLebs : Nat
  orphanLebs : Nat
  journalHeads : Nat
  fanout : Nat
  saveCount : Nat
  deriving BEq

def Geometry.firstLpt (g : Geometry) := 3 + g.logLebs
def Geometry.firstOrphan (g : Geometry) := g.firstLpt + g.lptLebs
def Geometry.firstMain (g : Geometry) := g.firstOrphan + g.orphanLebs
def Geometry.mainBytes (g : Geometry) := (g.lebCount - g.firstMain) * g.lebSize

def Geometry.valid (g : Geometry) : Bool :=
  8 ≤ g.minIO && (g.minIO &&& (g.minIO - 1)) == 0 &&
  15 * 1024 ≤ g.lebSize && g.lebSize % g.minIO == 0 &&
  g.logLebs ≥ 2 && g.lptLebs ≥ 2 && g.orphanLebs ≥ 1 &&
  g.firstMain + 9 ≤ g.lebCount && g.lebCount ≤ g.maxLebCount &&
  3 * g.lebSize ≤ g.maxBudBytes && g.maxBudBytes ≤ g.mainBytes &&
  g.journalHeads == 1 && 3 ≤ g.fanout && g.fanout ≤ 65535 &&
  28 + g.fanout * 20 ≤ g.lebSize &&
  (g.saveCount ≤ 256 || g.firstMain + g.saveCount ≤ g.maxLebCount)

def Geometry.inLog (g : Geometry) (n : Nat) : Bool := 3 ≤ n && n < g.firstLpt
def Geometry.inLpt (g : Geometry) (n : Nat) : Bool := g.firstLpt ≤ n && n < g.firstOrphan
def Geometry.inMain (g : Geometry) (n : Nat) : Bool := g.firstMain ≤ n && n < g.lebCount

def Geometry.contains (g : Geometry) (t : Target) : Bool :=
  g.inMain t.address.leb && t.address.offset % 8 == 0 &&
    t.address.offset + t.length ≤ g.lebSize

/-- A target admitted in the main area neither aliases a metadata LEB nor
crosses the end of the volume when addressed in a concatenation of LEBs. -/
theorem Geometry.target_bounds {g : Geometry} {t : Target} (h : g.contains t = true) :
    g.firstMain * g.lebSize ≤ t.address.leb * g.lebSize + t.address.offset ∧
    t.address.leb * g.lebSize + t.address.offset + t.length ≤ g.lebCount * g.lebSize := by
  simp [Geometry.contains, Geometry.inMain] at h
  have below : g.firstMain ≤ t.address.leb := by omega
  have above : t.address.leb < g.lebCount := by omega
  have lo := Nat.mul_le_mul_right g.lebSize below
  have hi : (t.address.leb + 1) * g.lebSize ≤ g.lebCount * g.lebSize :=
    Nat.mul_le_mul_right g.lebSize above
  rw [Nat.succ_mul] at hi
  omega

private def Geometry.encode (g : Geometry) : Result ByteArray :=
  fields [writeLE .u32 g.minIO, writeLE .u32 g.lebSize, writeLE .u32 g.lebCount,
    writeLE .u32 g.maxLebCount, writeLE .u64 g.maxBudBytes, writeLE .u32 g.logLebs,
    writeLE .u32 g.lptLebs, writeLE .u32 g.orphanLebs, writeLE .u32 g.journalHeads,
    writeLE .u32 g.fanout, writeLE .u32 g.saveCount]

private def Geometry.read (b : ByteArray) : Result Geometry := do
  let w (p : Nat) := readLE b p .u32
  return ⟨← w 8, ← w 12, ← w 16, ← w 20, ← readLE b 24 .u64, ← w 32, ← w 36,
    ← w 40, ← w 44, ← w 48, ← w 52⟩

structure Superblock where
  keyHash : Nat
  flags : Nat
  geometry : Geometry
  version : Nat
  compression : Nat
  reserveUid : Nat
  reserveGid : Nat
  reserveSize : Nat
  timeGranularity : Nat
  uuid : ByteArray
  roCompat : Nat
  hmac : ByteArray
  hmacWkm : ByteArray
  hashAlgorithm : Nat
  masterHash : ByteArray
  deriving BEq

def Superblock.authenticated (s : Superblock) : Bool := s.flags.testBit 5
def Superblock.encrypted (s : Superblock) : Bool := s.flags.testBit 4

def Superblock.check (s : Superblock) : Result Unit := do
  if (s.version != 4 && s.version != 5) || s.roCompat != 0 then throw .version
  if s.keyHash > 1 then throw .key
  if s.flags > 0x3e || s.flags.testBit 0 || (s.version == 5 && !s.flags.testBit 3) ||
      (s.version == 4 && s.encrypted) then throw .flags
  if !s.geometry.valid || s.reserveSize > s.geometry.mainBytes ||
      s.timeGranularity == 0 || s.timeGranularity > 1000000000 then throw .geometry
  if s.compression > 3 then throw .compression
  if s.uuid.size != 16 || s.hmac.size != 64 || s.hmacWkm.size != 64 ||
      s.masterHash.size != 64 then throw .length

def Superblock.encode (s : Superblock) : Result ByteArray := do
  s.check
  fields [.ok (zeros 2), writeLE .u8 s.keyHash, writeLE .u8 0, writeLE .u32 s.flags,
    s.geometry.encode, writeLE .u32 s.version, writeLE .u16 s.compression, .ok (zeros 2),
    writeLE .u32 s.reserveUid, writeLE .u32 s.reserveGid, writeLE .u64 s.reserveSize,
    writeLE .u32 s.timeGranularity, .ok s.uuid, writeLE .u32 s.roCompat, .ok s.hmac,
    .ok s.hmacWkm, writeLE .u16 s.hashAlgorithm, .ok s.masterHash, .ok (zeros 3774)]

def Superblock.decode (b : ByteArray) : Result Superblock := do
  if b.size != 4072 then throw .length
  reserved b 0 2
  if (← readLE b 3 .u8) != 0 then throw .key
  reserved b 62 2
  reserved b 298 3774
  let w (p : Nat) := readLE b p .u32
  let s : Superblock := ⟨← readLE b 2 .u8, ← w 4, ← Geometry.read b, ← w 56,
    ← readLE b 60 .u16, ← w 64, ← w 68, ← readLE b 72 .u64, ← w 80, ← slice b 84 16,
    ← w 100, ← slice b 104 64, ← slice b 168 64, ← readLE b 232 .u16, ← slice b 234 64⟩
  s.check
  return s

-- A 16 KiB LEB, 17 active LEBs, three journal buds and one data head.
private def superBody := ByteArray.mk #[
  0, 0, 0, 0, 8, 0, 0, 0, 8, 0, 0, 0, 0, 64, 0, 0,
  17, 0, 0, 0, 32, 0, 0, 0, 0, 192, 0, 0, 0, 0, 0, 0,
  2, 0, 0, 0, 2, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0,
  8, 0, 0, 0, 0, 1, 0, 0, 5, 0, 0, 0, 3, 0, 0, 0] ++
  zeros 16 ++ ByteArray.mk #[1, 0, 0, 0] ++ "0123456789abcdef".toUTF8 ++ zeros 3972

#guard ((Superblock.decode superBody).toOption.map (·.geometry)) ==
  some ⟨8, 16384, 17, 32, 49152, 2, 2, 1, 1, 8, 256⟩
#guard ((Superblock.decode superBody).bind Superblock.encode).toOption == some superBody
#guard Superblock.decode (superBody.set! 3 1) matches .error .key
#guard Superblock.decode (superBody.set! 4 0) matches .error .flags
#guard Superblock.decode (superBody.set! 8 12) matches .error .geometry
#guard Superblock.decode (superBody.set! 16 16) matches .error .geometry
#guard Superblock.decode (superBody.set! 20 16) matches .error .geometry
#guard Superblock.decode (superBody.set! 25 191) matches .error .geometry
#guard Superblock.decode (superBody.set! 48 2) matches .error .geometry
#guard Superblock.decode (superBody.set! 56 6) matches .error .version
#guard Superblock.decode (superBody.set! 80 0) matches .error .geometry
#guard Superblock.decode (superBody.set! 4071 1) matches .error .reserved

structure Master where
  highestInum : Nat
  commit : Nat
  flags : Nat
  logLeb : Nat
  root : Target
  gcLeb : Nat
  indexHead : Address
  indexSize : Nat
  free : Nat
  dirty : Nat
  used : Nat
  dead : Nat
  dark : Nat
  lptRoot : Address
  lptHead : Address
  lptTable : Address
  lptSave : Address
  scanLeb : Nat
  emptyLebs : Nat
  indexLebs : Nat
  lebCount : Nat
  rootHash : ByteArray
  lptHash : ByteArray
  hmac : ByteArray
  deriving BEq

private def Master.check (m : Master) : Result Unit := do
  if m.flags > 7 then throw .flags
  if m.highestInum ≥ 0xffffff00 then throw .inode
  unless Kind.index.validLength m.root.length do throw .length
  if m.rootHash.size != 64 || m.lptHash.size != 64 || m.hmac.size != 64 then throw .length
  if [m.root.address.offset, m.indexHead.offset, m.indexSize, m.free, m.dirty, m.used,
      m.dead, m.dark].any (fun n => n % 8 != 0) then throw .alignment

def Master.encode (m : Master) : Result ByteArray := do
  m.check
  fields [writeLE .u64 m.highestInum, writeLE .u64 m.commit, writeLE .u32 m.flags,
    writeLE .u32 m.logLeb, m.root.encode, writeLE .u32 m.gcLeb, m.indexHead.encode,
    writeLE .u64 m.indexSize, writeLE .u64 m.free, writeLE .u64 m.dirty, writeLE .u64 m.used,
    writeLE .u64 m.dead, writeLE .u64 m.dark, m.lptRoot.encode, m.lptHead.encode,
    m.lptTable.encode, m.lptSave.encode, writeLE .u32 m.scanLeb, writeLE .u32 m.emptyLebs,
    writeLE .u32 m.indexLebs, writeLE .u32 m.lebCount, .ok m.rootHash, .ok m.lptHash,
    .ok m.hmac, .ok (zeros 152)]

def Master.decode (b : ByteArray) : Result Master := do
  if b.size != 488 then throw .length
  reserved b 336 152
  let w (p : Nat) := readLE b p .u32
  let q (p : Nat) := readLE b p .u64
  let a := Address.readAt b
  let m : Master := ⟨← q 0, ← q 8, ← w 16, ← w 20, ← Target.readAt b 24, ← w 36,
    ← a 40, ← q 48, ← q 56, ← q 64, ← q 72, ← q 80, ← q 88, ← a 96, ← a 104, ← a 112,
    ← a 120, ← w 128, ← w 132, ← w 136, ← w 140, ← slice b 144 64, ← slice b 208 64,
    ← slice b 272 64⟩
  m.check
  return m

/-- Cross-check a decoded master against the same volume before resizing.
LPT object sizes and the contents of the two master copies require more context. -/
def Master.checkOn (m : Master) (s : Superblock) (sequence : Nat) : Result Unit := do
  let g := s.geometry
  let main := g.lebCount - g.firstMain
  if sequence ≥ 0xffffffffff000000 || m.commit ≥ sequence || m.lebCount != g.lebCount then
    throw .geometry
  if !g.inLog m.logLeb || !g.contains m.root || !g.inMain m.gcLeb || !g.inMain m.scanLeb then
    throw .reference
  let validHead (a : Address) := a.offset ≤ g.lebSize && a.offset % g.minIO == 0
  let validLpt (a : Address) := g.inLpt a.leb && a.offset < g.lebSize
  if !g.inMain m.indexHead.leb || !validHead m.indexHead || !g.inLpt m.lptHead.leb ||
      !validHead m.lptHead || !validLpt m.lptRoot || !validLpt m.lptTable ||
      (s.flags.testBit 1 && !validLpt m.lptSave) then throw .reference
  if m.emptyLebs + 2 > main || m.indexLebs + 1 > main || m.indexSize ≥ g.mainBytes ||
      m.free + m.dirty + m.used > g.mainBytes || m.dead + m.dark + m.used + m.indexSize > g.mainBytes ||
      m.dead > m.free + m.dirty || m.dark > m.free + m.dirty then throw .geometry

private def masterBody := ByteArray.mk #[
  64, 0, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0,
  2, 0, 0, 0, 3, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0, 0,
  48, 0, 0, 0, 10, 0, 0, 0, 8, 0, 0, 0, 48, 0, 0, 0] ++
  ((zeros 48).set! 0 48) ++ ByteArray.mk #[
  5, 0, 0, 0, 0, 0, 0, 0, 5, 0, 0, 0, 16, 0, 0, 0,
  5, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  8, 0, 0, 0, 6, 0, 0, 0, 1, 0, 0, 0, 17, 0, 0, 0] ++ zeros 344

private def checkMaster (body : ByteArray) : Result Unit := do
  let m ← Master.decode body
  m.checkOn (← Superblock.decode superBody) 3

#guard ((Master.decode masterBody).bind Master.encode).toOption == some masterBody
#guard checkMaster masterBody matches .ok ()
#guard checkMaster (masterBody.set! 8 3) matches .error .geometry
#guard checkMaster (masterBody.set! 24 7) matches .error .reference
#guard checkMaster (masterBody.set! 28 3) matches .error .alignment
#guard checkMaster (masterBody.set! 58 3) matches .error .geometry
#guard checkMaster (masterBody.set! 96 8) matches .error .reference
#guard checkMaster (masterBody.set! 336 1) matches .error .reserved

end Lutils.Ubifs
