-- SPDX-License-Identifier: Apache-2.0
import Lutils.Compression.Lzo
import Lutils.Shared.LegacySum
import Lutils.Shared.RoundUp

namespace Lutils.Compression.Lzop

def magic : ByteArray := ⟨#[0x89, 76, 90, 79, 0, 13, 10, 26, 10]⟩

private def malformed := "invalid lzop archive"

private def adlerModulus : Nat := 65521
private def adlerRadix : Nat := 65536

private def adlerStep (s : Nat × Nat) (byte : UInt8) : Nat × Nat :=
  let a := (s.1 + byte.toNat) % adlerModulus
  (a, (s.2 + a) % adlerModulus)

def adler32 (data : ByteArray) : Nat :=
  let (a, b) := foldBytes adlerStep (1, 0) data
  adlerRadix * b + a

theorem adler32_fits (data : ByteArray) : adler32 data < 2^32 := by
  have bound := foldBytes_invariant adlerStep (1, 0) data
    (fun _ s => s.1 < adlerModulus ∧ s.2 < adlerModulus) (by decide)
    (fun _ _ _ _ => ⟨Nat.mod_lt _ (by decide), Nat.mod_lt _ (by decide)⟩)
  unfold adlerModulus at bound
  dsimp [adler32, adlerRadix]
  omega

#guard adler32 ByteArray.empty == 1
#guard adler32 "Wikipedia".toUTF8 == 0x11e60398

private def readBE (data : ByteArray) (pos count : Nat) : Except String Nat :=
  if pos + count ≤ data.size then
    .ok (foldBytes (fun n b => 256 * n + b.toNat) 0 (data.extract pos (pos + count)))
  else .error malformed

private def wordBytes : Nat := 4

private def push16 (out : ByteArray) (n : Nat) : ByteArray :=
  (out.push (n >>> 8).toUInt8).push n.toUInt8

private def push32 (out : ByteArray) (n : Nat) : ByteArray :=
  [24, 16, 8, 0].foldl (fun bytes shift => bytes.push (n >>> shift).toUInt8) out

private inductive Checksum where
  | adler | crc

private def Checksum.compute : Checksum → ByteArray → Nat
  | .adler => adler32
  | .crc => fun bytes => (LegacySum.crc32b bytes).toNat

private def check (src : ByteArray) (pos : Nat) (algorithm : Checksum) (data : ByteArray) :
    Except String Nat := do
  let actual := algorithm.compute data
  unless (← readBE src pos wordBytes) == actual do throw "lzop checksum mismatch"
  return pos + wordBytes

private def minVersion : Nat := 0x0900
private def modernVersion : Nat := 0x0940
private def maxReaderVersion : Nat := 0x1040
private def requiredVersionOffset : Nat := 4

private def methodLzo1x1 : Nat := 1
private def methodLzo1x999 : Nat := 3

-- Offsets after the magic. Modern headers add a required reader version,
-- a compression level and the high word of the timestamp.
private structure HeaderLayout where
  method : Nat
  flags : Nat
  nameLength : Nat

private def legacyLayout : HeaderLayout := { method := 4, flags := 5, nameLength := 17 }
private def modernLayout : HeaderLayout := { method := 6, flags := 8, nameLength := 24 }

namespace Flag
private def rawAdler : Nat := 0x0001
private def packedAdler : Nat := 0x0002
private def extraField : Nat := 0x0040
private def rawCrc : Nat := 0x0100
private def packedCrc : Nat := 0x0200
private def headerCrc : Nat := 0x1000
private def unsupported : Nat := 0x000fcc00
private def unix : Nat := 0x03000000
end Flag

/-- The name and timestamps are metadata only. Never use an archive
pathname to select a local destination. Support both header layouts. -/
private def header (src : ByteArray) (start : Nat) : Except String (Nat × Nat) := do
  unless src.extract start (start + magic.size) == magic do throw malformed
  let p := start + magic.size
  let version ← readBE src p 2
  if version < minVersion then throw malformed
  let modern := decide (version ≥ modernVersion)
  let layout := if modern then modernLayout else legacyLayout
  if modern then
    let needed ← readBE src (p + requiredVersionOffset) 2
    unless minVersion ≤ needed && needed ≤ maxReaderVersion do throw "unsupported lzop version"
  let method ← readBE src (p + layout.method) 1
  unless methodLzo1x1 ≤ method && method ≤ methodLzo1x999 do throw "unsupported lzop method"
  let flags ← readBE src (p + layout.flags) wordBytes
  if flags &&& Flag.unsupported != 0 then throw "unsupported lzop flags"
  let lenPos := p + layout.nameLength
  let n ← readBE src lenPos 1
  let stop := lenPos + 1 + n
  let algorithm : Checksum := if flags &&& Flag.headerCrc != 0 then .crc else .adler
  let pos ← check src stop algorithm (src.extract p stop)
  if flags &&& Flag.extraField == 0 then return (flags, pos)
  let extra ← readBE src pos wordBytes
  let next := pos + wordBytes + extra
  if next > src.size then throw malformed
  return (flags, ← check src next algorithm (src.extract pos next))

private def maxBlockBytes : Nat := 64 * 1024 * 1024
private def maxOutputBytes : Nat := 256 * 1024 * 1024

def validBlock (total raw stored : Nat) : Bool :=
  0 < stored && stored ≤ raw && raw ≤ maxBlockBytes && total + raw ≤ maxOutputBytes

theorem validBlock_bounds (total raw stored : Nat) (h : validBlock total raw stored = true) :
    0 < raw ∧ stored ≤ raw ∧ raw ≤ 67108864 ∧ total + raw ≤ 268435456 := by
  simp only [validBlock, Bool.and_eq_true, decide_eq_true_eq, and_assoc] at h
  exact ⟨Nat.lt_of_lt_of_le h.1 h.2.1, h.2⟩

private def checks (flags adlerBit crcBit : Nat) : List Checksum :=
  (if flags &&& adlerBit != 0 then [.adler] else []) ++
  (if flags &&& crcBit != 0 then [.crc] else [])

private def verify (algorithms : List Checksum) (src data : ByteArray) (start : Nat) :
    Except String Unit :=
  discard <| algorithms.foldlM (fun pos algorithm =>
    check src pos algorithm data) start

/-- Checksums of the raw block come first on disk. Validate the packed
block first to avoid feeding corrupted data into the decoder. -/
private def block (src : ByteArray) (pos flags total raw : Nat) :
    Except String (ByteArray × Nat) := do
  let stored ← readBE src pos wordBytes
  unless validBlock total raw stored do throw "invalid or oversized lzop block"
  let plain := checks flags Flag.rawAdler Flag.rawCrc
  let packed := if stored < raw then checks flags Flag.packedAdler Flag.packedCrc else []
  let plainStart := pos + wordBytes
  let packedStart := plainStart + wordBytes * plain.length
  let start := packedStart + wordBytes * packed.length
  let stop := start + stored
  if stop > src.size then throw malformed
  let chunk := src.extract start stop
  verify packed src chunk packedStart
  let data ← if stored == raw then pure chunk else Lzo.decode chunk raw
  verify plain src data plainStart
  return (data, stop)

/-- Each step consumes at least the four-byte size field. A zero field
ends a member, so any following input must start with another header. -/
private def members (src : ByteArray) : Nat → Nat → Nat → ByteArray → Except String ByteArray
  | 0, _, _, _ => .error malformed
  | fuel + 1, flags, pos, out => do
    let nextField := pos + wordBytes
    match ← readBE src pos wordBytes with
    | 0 =>
      if nextField == src.size then return out
      let (newFlags, next) ← header src nextField
      members src fuel newFlags next out
    | raw =>
      let (data, next) ← block src nextField flags out.size raw
      members src fuel flags next (out ++ data)

def decode (src : ByteArray) : Except String ByteArray := do
  let (flags, start) ← header src 0
  members src (src.size / wordBytes) flags start ByteArray.empty

private def encodeBlock (out raw : ByteArray) : ByteArray :=
  let compressed := Lzo.encode raw
  let bytes := if compressed.size < raw.size then compressed else raw
  let sizes := push32 (push32 out raw.size) bytes.size
  push32 sizes (adler32 raw) ++ bytes

/-- Deterministic 1.03 header with no mode, timestamp or filename. -/
private def encodedHeader : ByteArray :=
  let writerVersion := 0x1030
  let lzoVersion := 0x20a0
  let level : UInt8 := 5
  let versions := [writerVersion, lzoVersion, modernVersion].foldl push16 ByteArray.empty
  let method := (versions.push methodLzo1x1.toUInt8).push level
  let flags := push32 method (Flag.unix ||| Flag.rawAdler)
  let fields := ([0, 0, 0].foldl push32 flags).push 0
  push32 (magic ++ fields) (adler32 fields)

private def blockBytes : Nat := 256 * 1024

/-- Include a final partial block. A zero-length block would terminate the member. -/
def blockCount (size : Nat) : Nat := ceilDiv size blockBytes

theorem block_index_valid (size index : Nat) :
    index < blockCount size ↔ index * 262144 < size := by
  have covered : blockCount size ≤ index ↔ size ≤ index * blockBytes :=
    Nat.lt_succ_iff.symm.trans (ceilDiv_lt_succ_iff size index (d := blockBytes) (by decide))
  exact Nat.not_le.symm.trans ((not_congr covered).trans Nat.not_le)

#guard [0, 1, 262144, 262145].map blockCount == [0, 1, 1, 2]

/-- Use stored blocks if a match stream would expand the input. -/
def encode (data : ByteArray) : ByteArray :=
  let indexes := List.range (blockCount data.size)
  let out := indexes.foldl (fun acc i =>
    encodeBlock acc (data.extract (i * blockBytes) ((i + 1) * blockBytes))) encodedHeader
  push32 out 0

#guard encodedHeader.extract 9 34 == ⟨#[0x10, 0x30, 0x20, 0xa0, 0x09, 0x40, 1, 5, 3, 0, 0, 1,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]⟩
#guard (decode (encode ByteArray.empty)).toOption == some ByteArray.empty
#guard
  let bytes := "123456789123456789123456789".toUTF8
  let archive := encode bytes
  (decode archive).toOption == some bytes &&
    (decode (archive ++ archive)).toOption == some (bytes ++ bytes) &&
    (decode (archive.set! 10 0)).toOption.isNone &&
    (decode (archive.extract 0 (archive.size - 1))).toOption.isNone

end Lutils.Compression.Lzop
