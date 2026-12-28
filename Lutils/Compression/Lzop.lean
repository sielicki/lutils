-- SPDX-License-Identifier: Apache-2.0
import Lutils.Compression.Lzo
import Lutils.Shared.LegacySum

namespace Lutils.Compression.Lzop

def magic : ByteArray := ⟨#[0x89, 76, 90, 79, 0, 13, 10, 26, 10]⟩

private def malformed := "invalid lzop archive"

private def adlerStep (s : Nat × Nat) (byte : UInt8) : Nat × Nat :=
  let a := (s.1 + byte.toNat) % 65521
  (a, (s.2 + a) % 65521)

def adler32 (data : ByteArray) : Nat :=
  let (a, b) := foldBytes adlerStep (1, 0) data
  65536 * b + a

theorem adler32_fits (data : ByteArray) : adler32 data < 2^32 := by
  have bound := foldBytes_invariant adlerStep (1, 0) data
    (fun _ s => s.1 < 65521 ∧ s.2 < 65521) (by decide)
    (fun _ _ _ _ => ⟨Nat.mod_lt _ (by decide), Nat.mod_lt _ (by decide)⟩)
  dsimp [adler32]
  omega

#guard adler32 ByteArray.empty == 1
#guard adler32 "Wikipedia".toUTF8 == 0x11e60398

private def readBE (data : ByteArray) (pos count : Nat) : Except String Nat :=
  if pos + count ≤ data.size then
    .ok (foldBytes (fun n b => 256 * n + b.toNat) 0 (data.extract pos (pos + count)))
  else .error malformed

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
  unless (← readBE src pos 4) == actual do throw "lzop checksum mismatch"
  return pos + 4

/-- The name and timestamps are metadata only. Never use an archive
pathname to select a local destination. Support both header layouts. -/
private def header (src : ByteArray) (start : Nat) : Except String (Nat × Nat) := do
  unless src.extract start (start + magic.size) == magic do throw malformed
  let p := start + magic.size
  let version ← readBE src p 2
  if version < 0x0900 then throw malformed
  let modern := decide (version ≥ 0x0940)
  if modern then
    let needed ← readBE src (p + 4) 2
    unless 0x0900 ≤ needed && needed ≤ 0x1040 do throw "unsupported lzop version"
  let method ← readBE src (p + if modern then 6 else 4) 1
  unless 1 ≤ method && method ≤ 3 do throw "unsupported lzop method"
  let flags ← readBE src (p + if modern then 8 else 5) 4
  if flags &&& 0xfcc00 != 0 then throw "unsupported lzop flags"
  let lenPos := p + if modern then 24 else 17
  let n ← readBE src lenPos 1
  let stop := lenPos + 1 + n
  let algorithm : Checksum := if flags &&& 0x1000 != 0 then .crc else .adler
  let pos ← check src stop algorithm (src.extract p stop)
  if flags &&& 0x40 == 0 then return (flags, pos)
  let extra ← readBE src pos 4
  let next := pos + 4 + extra
  if next > src.size then throw malformed
  return (flags, ← check src next algorithm (src.extract pos next))

def validBlock (total raw stored : Nat) : Bool :=
  0 < stored && stored ≤ raw && raw ≤ 64 * 1024 * 1024 && total + raw ≤ 256 * 1024 * 1024

theorem validBlock_bounds (total raw stored : Nat) (h : validBlock total raw stored = true) :
    0 < raw ∧ stored ≤ raw ∧ raw ≤ 67108864 ∧ total + raw ≤ 268435456 := by
  simp [validBlock] at h
  omega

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
  let stored ← readBE src pos 4
  unless validBlock total raw stored do throw "invalid or oversized lzop block"
  let plain := checks flags 1 256
  let packed := if stored < raw then checks flags 2 512 else []
  let plainStart := pos + 4
  let packedStart := plainStart + 4 * plain.length
  let start := packedStart + 4 * packed.length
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
    match ← readBE src pos 4 with
    | 0 =>
      if pos + 4 == src.size then return out
      let (newFlags, next) ← header src (pos + 4)
      members src fuel newFlags next out
    | raw =>
      let (data, next) ← block src (pos + 4) flags out.size raw
      members src fuel flags next (out ++ data)

def decode (src : ByteArray) : Except String ByteArray := do
  let (flags, start) ← header src 0
  members src (src.size / 4) flags start ByteArray.empty

private def encodeBlock (out raw : ByteArray) : ByteArray :=
  let compressed := Lzo.encode raw
  let bytes := if compressed.size < raw.size then compressed else raw
  let sizes := push32 (push32 out raw.size) bytes.size
  push32 sizes (adler32 raw) ++ bytes

/-- Deterministic 1.03 header, method LZO1X-1 with Adler-32 over plaintext.
Use stored blocks if a match stream would expand the input. -/
def encode (data : ByteArray) : ByteArray :=
  let fields := ByteArray.mk #[0x10, 0x30, 0x20, 0xa0, 0x09, 0x40, 1, 5, 3, 0, 0, 1,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
  let initial := push32 (magic ++ fields) (adler32 fields)
  let width := 256 * 1024
  let indexes := List.range ((data.size + width - 1) / width)
  let out := indexes.foldl (fun acc i =>
    encodeBlock acc (data.extract (i * width) ((i + 1) * width))) initial
  push32 out 0

#guard (decode (encode ByteArray.empty)).toOption == some ByteArray.empty
#guard
  let bytes := "123456789123456789123456789".toUTF8
  let archive := encode bytes
  (decode archive).toOption == some bytes &&
    (decode (archive ++ archive)).toOption == some (bytes ++ bytes) &&
    (decode (archive.set! 10 0)).toOption.isNone &&
    (decode (archive.extract 0 (archive.size - 1))).toOption.isNone

end Lutils.Compression.Lzop
