-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.ByteUnits
import Lutils.Shared.TimeUnits
import Lutils.Shared.Ubifs.Index

namespace Lutils.Ubifs
open Wire

-- The superblock and two master copies precede the log. Linux ubifs-media.h
-- gives separate minima for the following areas, all in logical eraseblocks.
def superblockLeb := 0
private def firstMasterLeb := superblockLeb + 1
private def masterCopies := 2
private def firstLogLeb := firstMasterLeb + masterCopies

def isMasterLeb (leb : Nat) : Bool := firstMasterLeb ≤ leb && leb < firstLogLeb

#guard [0, 1, 2, 3].filter isMasterLeb == [1, 2]

private def minLogLebs := 2
private def minLptLebs := 2
private def minOrphanLebs := 1
private def dataHeads := 1
def journalHeadCount := dataHeads + 2  -- Include the base and garbage collection heads.
private def minBudLebs := journalHeadCount  -- One bud per head.
private def minMainLebs := minBudLebs + 6  -- Three index, GC, deletion and committed data.
private def minLebBytes := 15 * ByteUnits.bytesPerKiB
private def minFanout := 3
private def defaultSaveCount := 256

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

def Geometry.firstLpt (g : Geometry) := firstLogLeb + g.logLebs
def Geometry.firstOrphan (g : Geometry) := g.firstLpt + g.lptLebs
def Geometry.firstMain (g : Geometry) := g.firstOrphan + g.orphanLebs
def Geometry.mainBytes (g : Geometry) := (g.lebCount - g.firstMain) * g.lebSize

/-- A LEB holds whole power-of-two I/O units large enough for node alignment. -/
private def Geometry.validIO (g : Geometry) : Bool :=
  Layout.nodeAlignment ≤ g.minIO && (g.minIO &&& (g.minIO - 1)) == 0 &&
  minLebBytes ≤ g.lebSize && g.lebSize % g.minIO == 0

/-- Check the area counts before computing the space available for journal buds. -/
private def Geometry.validAreas (g : Geometry) : Bool :=
  g.logLebs ≥ minLogLebs && g.lptLebs ≥ minLptLebs && g.orphanLebs ≥ minOrphanLebs &&
  g.firstMain + minMainLebs ≤ g.lebCount && g.lebCount ≤ g.maxLebCount

/-- The basic fanout check uses the smallest branch width. Volume reads
also check the extra space needed for authentication digests. -/
private def Geometry.validFanout (g : Geometry) : Bool :=
  minFanout ≤ g.fanout && g.fanout ≤ Layout.maxBranchCount &&
  Layout.indexBytes g.fanout 0 ≤ g.lebSize

def Geometry.valid (g : Geometry) : Bool :=
  g.validIO && g.validAreas &&
  minBudLebs * g.lebSize ≤ g.maxBudBytes && g.maxBudBytes ≤ g.mainBytes &&
  g.journalHeads == dataHeads && g.validFanout &&
  (g.saveCount ≤ defaultSaveCount || g.firstMain + g.saveCount ≤ g.maxLebCount)

def Geometry.inLog (g : Geometry) (n : Nat) : Bool := firstLogLeb ≤ n && n < g.firstLpt
def Geometry.inLpt (g : Geometry) (n : Nat) : Bool := g.firstLpt ≤ n && n < g.firstOrphan
def Geometry.inMain (g : Geometry) (n : Nat) : Bool := g.firstMain ≤ n && n < g.lebCount

def Geometry.contains (g : Geometry) (t : Target) : Bool :=
  g.inMain t.address.leb && t.address.offset % Layout.nodeAlignment == 0 &&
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

-- Superblock feature bit positions in the on-flash flags word.
private def bigLptBit := 1
private def doubleHashBit := 3
private def encryptionBit := 4
private def authenticationBit := 5
private def featureMask := 0x3e
private def firstFormat := 4
private def doubleHashFormat := 5
private def readOnlyCompat := 0
private def simpleKeyFormat := 0
private def maxKeyHash := 1

def Superblock.authenticated (s : Superblock) : Bool := s.flags.testBit authenticationBit
def Superblock.encrypted (s : Superblock) : Bool := s.flags.testBit encryptionBit

/-- Format 5 requires double hashing and introduced encrypted files. -/
private def Superblock.validFlags (s : Superblock) : Bool :=
  (s.flags &&& featureMask) == s.flags &&
  (s.version != doubleHashFormat || s.flags.testBit doubleHashBit) &&
  (s.version != firstFormat || !s.encrypted)

/-- Both metadata nodes reserve three full hash or HMAC slots regardless of
the selected digest algorithm. -/
private def validDigestSlots (a b c : ByteArray) : Bool :=
  a.size == Layout.maxDigestBytes && b.size == Layout.maxDigestBytes &&
  c.size == Layout.maxDigestBytes

private def readDigestSlot (b : ByteArray) (offset : Nat) : Result ByteArray :=
  slice b offset Layout.maxDigestBytes

-- Offsets are relative to the end of the common header. Derive the tail
-- padding from the last slot so the reader and writer use the same extent.
private def superBodyBytes := Layout.fixedSize .superblock - headerSize
private def uuidBytes := 16
private def uuidOffset := 84
private def compatOffset := uuidOffset + uuidBytes
private def hmacOffset := compatOffset + Width.bytes .u32
private def wkmOffset := hmacOffset + Layout.maxDigestBytes
private def algorithmOffset := wkmOffset + Layout.maxDigestBytes
private def masterHashOffset := algorithmOffset + Width.bytes .u16
private def superPaddingOffset := masterHashOffset + Layout.maxDigestBytes
private def superPaddingBytes := superBodyBytes - superPaddingOffset

def Superblock.check (s : Superblock) : Result Unit := do
  if (s.version != firstFormat && s.version != doubleHashFormat) || s.roCompat != readOnlyCompat then
    throw .version
  if s.keyHash > maxKeyHash then throw .key
  unless s.validFlags do throw .flags
  if !s.geometry.valid || s.reserveSize > s.geometry.mainBytes ||
      s.timeGranularity == 0 || s.timeGranularity > TimeUnits.nanosPerSecond then throw .geometry
  if s.compression > Layout.maxCompressionCode then throw .compression
  if s.uuid.size != uuidBytes || !validDigestSlots s.hmac s.hmacWkm s.masterHash then throw .length

def Superblock.encode (s : Superblock) : Result ByteArray := do
  s.check
  fields [.ok (zeros 2), writeLE .u8 s.keyHash, writeLE .u8 simpleKeyFormat, writeLE .u32 s.flags,
    s.geometry.encode, writeLE .u32 s.version, writeLE .u16 s.compression, .ok (zeros 2),
    writeLE .u32 s.reserveUid, writeLE .u32 s.reserveGid, writeLE .u64 s.reserveSize,
    writeLE .u32 s.timeGranularity, .ok s.uuid, writeLE .u32 s.roCompat, .ok s.hmac,
    .ok s.hmacWkm, writeLE .u16 s.hashAlgorithm, .ok s.masterHash, .ok (zeros superPaddingBytes)]

def Superblock.decode (b : ByteArray) : Result Superblock := do
  if b.size != superBodyBytes then throw .length
  reserved b 0 2
  if (← readLE b 3 .u8) != simpleKeyFormat then throw .key
  reserved b 62 2
  reserved b superPaddingOffset superPaddingBytes
  let w (p : Nat) := readLE b p .u32
  let s : Superblock := ⟨← readLE b 2 .u8, ← w 4, ← Geometry.read b, ← w 56,
    ← readLE b 60 .u16, ← w 64, ← w 68, ← readLE b 72 .u64, ← w 80,
    ← slice b uuidOffset uuidBytes, ← w compatOffset, ← readDigestSlot b hmacOffset,
    ← readDigestSlot b wkmOffset, ← readLE b algorithmOffset .u16,
    ← readDigestSlot b masterHashOffset⟩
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

-- The inode and sequence watermarks are exclusive, as in Linux master.c.
private def inodeWatermark := 0xffffff00
private def sequenceWatermark := 0xffffffffff000000
private def masterFlagMask := 0x07  -- Dirty, no orphans and recovery.

private def masterBodyBytes := Layout.fixedSize .master - headerSize
private def rootHashOffset := 144
private def lptHashOffset := rootHashOffset + Layout.maxDigestBytes
private def masterHmacOffset := lptHashOffset + Layout.maxDigestBytes
private def masterPaddingOffset := masterHmacOffset + Layout.maxDigestBytes
private def masterPaddingBytes := masterBodyBytes - masterPaddingOffset

private def Master.check (m : Master) : Result Unit := do
  if m.flags > masterFlagMask then throw .flags
  if m.highestInum ≥ inodeWatermark then throw .inode
  unless Kind.index.validLength m.root.length do throw .length
  unless validDigestSlots m.rootHash m.lptHash m.hmac do throw .length
  if [m.root.address.offset, m.indexHead.offset, m.indexSize, m.free, m.dirty, m.used,
      m.dead, m.dark].any (fun n => n % Layout.nodeAlignment != 0) then throw .alignment

def Master.encode (m : Master) : Result ByteArray := do
  m.check
  fields [writeLE .u64 m.highestInum, writeLE .u64 m.commit, writeLE .u32 m.flags,
    writeLE .u32 m.logLeb, m.root.encode, writeLE .u32 m.gcLeb, m.indexHead.encode,
    writeLE .u64 m.indexSize, writeLE .u64 m.free, writeLE .u64 m.dirty, writeLE .u64 m.used,
    writeLE .u64 m.dead, writeLE .u64 m.dark, m.lptRoot.encode, m.lptHead.encode,
    m.lptTable.encode, m.lptSave.encode, writeLE .u32 m.scanLeb, writeLE .u32 m.emptyLebs,
    writeLE .u32 m.indexLebs, writeLE .u32 m.lebCount, .ok m.rootHash, .ok m.lptHash,
    .ok m.hmac, .ok (zeros masterPaddingBytes)]

def Master.decode (b : ByteArray) : Result Master := do
  if b.size != masterBodyBytes then throw .length
  reserved b masterPaddingOffset masterPaddingBytes
  let w (p : Nat) := readLE b p .u32
  let q (p : Nat) := readLE b p .u64
  let a := Address.readAt b
  let m : Master := ⟨← q 0, ← q 8, ← w 16, ← w 20, ← Target.readAt b 24, ← w 36,
    ← a 40, ← q 48, ← q 56, ← q 64, ← q 72, ← q 80, ← q 88, ← a 96, ← a 104, ← a 112,
    ← a 120, ← w 128, ← w 132, ← w 136, ← w 140, ← readDigestSlot b rootHashOffset,
    ← readDigestSlot b lptHashOffset, ← readDigestSlot b masterHmacOffset⟩
  m.check
  return m

/-- A write head may sit at the end of a full LEB. A stored LPT object must
start strictly inside its LEB. Only the big LPT model uses the save table. -/
private def Master.validHeads (m : Master) (s : Superblock) : Bool :=
  let g := s.geometry
  let head (a : Address) := a.offset ≤ g.lebSize && a.offset % g.minIO == 0
  let lpt (a : Address) := g.inLpt a.leb && a.offset < g.lebSize
  g.inMain m.indexHead.leb && head m.indexHead && g.inLpt m.lptHead.leb &&
    head m.lptHead && lpt m.lptRoot && lpt m.lptTable &&
    (!s.flags.testBit bigLptBit || lpt m.lptSave)

/-- The main area needs at least two occupied LEBs and one outside the
index. Dead and dark space each draw from the free and dirty bytes. -/
private def Master.validSpace (m : Master) (g : Geometry) : Bool :=
  let main := g.lebCount - g.firstMain
  let minOccupied := 2
  let minOutsideIndex := 1
  let reclaimable := m.free + m.dirty
  m.emptyLebs + minOccupied ≤ main && m.indexLebs + minOutsideIndex ≤ main &&
    m.indexSize < g.mainBytes && reclaimable + m.used ≤ g.mainBytes &&
    m.dead + m.dark + m.used + m.indexSize ≤ g.mainBytes &&
    m.dead ≤ reclaimable && m.dark ≤ reclaimable

/-- Cross-check a decoded master against the same volume before resizing.
LPT object sizes and the contents of the two master copies require more context. -/
def Master.checkOn (m : Master) (s : Superblock) (sequence : Nat) : Result Unit := do
  let g := s.geometry
  if sequence ≥ sequenceWatermark || m.commit ≥ sequence || m.lebCount != g.lebCount then
    throw .geometry
  if !g.inLog m.logLeb || !g.contains m.root || !g.inMain m.gcLeb || !g.inMain m.scanLeb then
    throw .reference
  unless m.validHeads s do throw .reference
  unless m.validSpace g do throw .geometry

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
