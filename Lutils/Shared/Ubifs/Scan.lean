-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ubifs.Node

namespace Lutils.Ubifs

/-- For an authenticated image, supply the byte width of the volume's hash.
The format reader checks sizes only and has no cryptographic dependencies. -/
structure Volume where
  superblock : Superblock
  digestSize : Nat := 0

-- Even a full index, including each branch's digest, must fit one eraseblock.
private def Volume.maxIndexBytes (v : Volume) : Nat :=
  Layout.indexBytes v.superblock.geometry.fanout v.digestSize

private def Volume.check (v : Volume) (leb : Nat) : Result Unit := do
  let s := v.superblock
  s.check
  if s.authenticated != (v.digestSize != 0) || v.digestSize > Layout.maxDigestBytes then throw .flags
  let g := s.geometry
  if leb ≥ g.lebCount || g.inLpt leb || v.maxIndexBytes > g.lebSize then
    throw .geometry

-- A referenced index must contain at least one branch and no partial branch.
private def Volume.indexLength (v : Volume) (n : Nat) : Bool :=
  Layout.indexBytes 1 v.digestSize ≤ n && n ≤ v.maxIndexBytes &&
    (n - Layout.indexHeaderBytes) % Layout.branchBytes v.digestSize == 0

-- The superblock and its optional signature share the first eraseblock.
-- Each master copy occupies a separate eraseblock immediately after it.
private def superblockLeb := 0
private def isMasterLeb (leb : Nat) : Bool := leb == 1 || leb == 2
private def encryptedInodeBit := 6

private def invalidNameByte (b : UInt8) : Bool := b == 0 || b == '/'.toNat.toUInt8

private def Volume.checkNode (v : Volume) (leb pos : Nat) (node : Node) : Result Unit := do
  let s := v.superblock
  let g := s.geometry
  match node.payload with
  | .superblock found =>
    if leb != superblockLeb || pos != 0 || found != s then throw .geometry
  | .signature _ =>
    if !s.authenticated || leb != superblockLeb || pos != Layout.fixedSize .superblock then
      throw .signature
  | .auth hmac =>
    if !s.authenticated || hmac.size != v.digestSize then throw .length
    unless g.inLog leb || g.inMain leb do throw .geometry
  | .master m =>
    if !isMasterLeb leb || pos % g.minIO != 0 then throw .geometry
    unless v.indexLength m.root.length do throw .index
    m.checkOn s node.sequence
  | .commitStart _ => unless g.inLog leb do throw .geometry
  | .reference start _ =>
    unless g.inLog leb do throw .geometry
    -- A full bud may be referenced at its end during a commit.
    if !g.inMain start.leb || start.offset > g.lebSize || start.offset % g.minIO != 0 then
      throw .reference
  | .orphan _ =>
    if leb < g.firstOrphan || leb ≥ g.firstMain then throw .geometry
  | .padding _ => pure ()
  | .index x =>
    unless g.inMain leb do throw .geometry
    if x.branches.size > g.fanout || x.digestSize != v.digestSize then throw .index
    for br in x.branches do
      unless g.contains br.target do throw .reference
      if x.level > 0 && !v.indexLength br.target.length then throw .index
  | .entry e =>
    unless g.inMain leb do throw .geometry
    unless e.key.slot == (← nameHash s.keyHash e.name) do throw .key
    if e.key.kind == .dent && !s.encrypted && e.name.data.any invalidNameByte then
      throw .name
  | .inode i =>
    unless g.inMain leb do throw .geometry
    if i.flags.testBit encryptedInodeBit && !s.encrypted then throw .flags
  | .data d =>
    unless g.inMain leb do throw .geometry
    if d.compressedSize != 0 && !s.encrypted then throw .flags
  | .truncation _ _ _ => unless g.inMain leb do throw .geometry

/-- Check a node within a single LEB or a prefix of that LEB. -/
def Volume.readAt (v : Volume) (leb : Nat) (bytes : ByteArray) (pos : Nat) :
    Result (Located bytes pos) :=
  if bytes.size ≤ v.superblock.geometry.lebSize then do
    v.check leb
    let item ← Node.readAt bytes pos
    v.checkNode leb pos item.node
    return item
  else .error .geometry

/-- A successful volume read consumes a nonempty span within a single LEB,
including all external padding. -/
theorem Volume.readAt_bounds {v : Volume} {leb pos : Nat} {bytes : ByteArray}
    {item : Located bytes pos} (h : v.readAt leb bytes pos = .ok item) :
    pos < item.nextOffset ∧ item.nextOffset ≤ v.superblock.geometry.lebSize := by
  unfold Volume.readAt at h
  split at h
  · have := item.positive
    have := item.covers
    have := item.bounded
    omega
  · contradiction

private def erasedByte : UInt8 := 0xff
private def shortPadByte : UInt8 := 0xce

private def erasedSuffix (bytes : ByteArray) (pos : Nat) : Bool :=
  (bytes.extract pos bytes.size).data.all (· == erasedByte)

-- Short padding is only valid when there is no room for a padding node.
-- Stop at that size so a longer run fails the alignment check.
private def shortPadLength (bytes : ByteArray) (pos : Nat) : Nat :=
  let window := bytes.extract pos (pos + Layout.fixedSize .padding)
  (window.data.toList.takeWhile (· == shortPadByte)).length

/-- Scan a complete logical eraseblock. Keep padding nodes in the result,
skip short 0xce runs and require an erased suffix to be entirely 0xff. -/
def Volume.scan (v : Volume) (leb : Nat) (bytes : ByteArray) : Result (Array (Nat × Node)) := do
  v.check leb
  if bytes.size != v.superblock.geometry.lebSize then throw .geometry
  go 0 #[]
where
  go (pos : Nat) (out : Array (Nat × Node)) : Result (Array (Nat × Node)) :=
    if more : pos < bytes.size then do
      if bytes[pos] == erasedByte then
        unless erasedSuffix bytes pos do throw .magic
        return out
      if bytes[pos] == shortPadByte then
        let gap := shortPadLength bytes pos
        if valid : 0 < gap ∧ gap % Layout.nodeAlignment = 0 then return ← go (pos + gap) out
        throw .alignment
      let item ← Node.readAt bytes pos
      v.checkNode leb pos item.node
      go item.nextOffset (out.push (pos, item.node))
    else .ok out
  termination_by bytes.size - pos
  decreasing_by
    · exact item.progress
    · omega

private def sampleSuper : Superblock :=
  ⟨0, 8, ⟨2048, 16384, 17, 32, 49152, 2, 2, 1, 1, 8, 256⟩, 5, 1, 0, 0, 0, 1,
    "0123456789abcdef".toUTF8, 0, Wire.zeros 64, Wire.zeros 64, 0, Wire.zeros 64⟩

private def sampleVolume : Volume := ⟨sampleSuper, 0⟩

#guard [28, 48, 49, 188, 208].map sampleVolume.indexLength == [false, true, false, true, false]
#guard
  let withDigest : Volume := ⟨sampleSuper, 32⟩
  [48, 80, 444, 496].map withDigest.indexLength == [false, true, true, false]

#guard shortPadLength (ByteArray.mk (Array.replicate 24 0xce)) 0 == 24
#guard shortPadLength (ByteArray.mk (Array.replicate 32 0xce)) 0 == 28

private def readSample (leb : Nat) (p : Payload) : Result Node := do
  let b ← Node.encode ⟨10, 0, p⟩
  let item ← sampleVolume.readAt leb (b ++ Wire.zeros (align8 b.size - b.size)) 0
  return item.node

#guard (readSample 0 (.superblock sampleSuper)).toOption == some ⟨10, 0, .superblock sampleSuper⟩
#guard readSample 3 (.reference ⟨9, 16384⟩ 2) matches .ok _
#guard readSample 3 (.reference ⟨9, 18432⟩ 2) matches .error .reference
#guard readSample 3 (.reference ⟨8, 8⟩ 2) matches .error .reference
#guard readSample 3 (.reference ⟨7, 0⟩ 1) matches .error .reference
#guard readSample 7 (.orphan ⟨8, true, #[68]⟩) matches .ok _
#guard readSample 8 (.orphan ⟨8, true, #[68]⟩) matches .error .geometry
#guard readSample 8 (.entry ⟨⟨1, .dent, 17138⟩, 64, 0, 0, "a".toUTF8⟩) matches .ok _
#guard readSample 8 (.entry ⟨⟨1, .dent, 17138⟩, 64, 0, 0, "b".toUTF8⟩) matches .error .key
#guard readSample 8 (.data ⟨⟨64, .data, 0⟩, 3, 0, 3, Wire.zeros 16⟩) matches .error .flags
#guard readSample 8 (.index ⟨0, #[⟨⟨⟨9, 16224⟩, 160⟩, ⟨1, .inode, 0⟩, Wire.zeros 0⟩]⟩)
  matches .ok _
#guard readSample 8 (.index ⟨0, #[⟨⟨⟨9, 16232⟩, 160⟩, ⟨1, .inode, 0⟩, Wire.zeros 0⟩]⟩)
  matches .error .reference
#guard readSample 8 (.index ⟨0, #[⟨⟨⟨9, 0⟩, 160⟩, ⟨1, .inode, 0⟩, Wire.zeros 32⟩]⟩)
  matches .error .index

private def sampleLog : Result ByteArray := do
  let start : Node := ⟨10, 0, .commitStart 9⟩
  let ref : Node := ⟨11, 0, .reference ⟨9, 2048⟩ 1⟩
  let pad : Node := ⟨0, 0, .padding 1916⟩
  return (← start.encode) ++ ByteArray.mk (Array.replicate 8 0xce) ++ (← ref.encode) ++
    (← pad.encode) ++ Wire.zeros 1916 ++ ByteArray.mk (Array.replicate 14336 0xff)

#guard (sampleLog.bind (sampleVolume.scan 3)).toOption.map (fun xs => xs.map Prod.fst) ==
  some #[0, 40, 104]
#guard (sampleLog.bind (fun b => sampleVolume.scan 3 (b.set! 16383 0))) matches .error .magic
#guard (sampleLog.bind (fun b => sampleVolume.scan 3 (b.set! 37 0))) matches .error .alignment
#guard (sampleLog.bind (fun b => sampleVolume.scan 3 (b.set! 64 8))) matches .error .checksum
#guard (sampleLog.bind (sampleVolume.scan 5)) matches .error .geometry
#guard sampleVolume.scan 3 (Wire.zeros 2048) matches .error .geometry

end Lutils.Ubifs
