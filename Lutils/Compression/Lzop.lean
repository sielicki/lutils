-- SPDX-License-Identifier: Apache-2.0
import Lutils.Compression.Lzo
import Lutils.Shared.LegacySum

namespace Lutils.Compression.Lzop

def magic : ByteArray := ⟨#[0x89, 76, 90, 79, 0, 13, 10, 26, 10]⟩

private def malformed := "invalid lzop archive"

def adler32 (data : ByteArray) : Nat := Id.run do
  let mut a := 1
  let mut b := 0
  for c in data do
    a := (a + c.toNat) % 65521
    b := (b + a) % 65521
  return 65536 * b + a

#guard adler32 ByteArray.empty == 1
#guard adler32 "Wikipedia".toUTF8 == 0x11e60398

private def readBE (data : ByteArray) (pos count : Nat) : Except String Nat := do
  let mut n := 0
  for i in [pos:pos+count] do
    let some b := data[i]? | throw malformed
    n := 256 * n + b.toNat
  return n

private def push32 (out : ByteArray) (n : Nat) : ByteArray := Id.run do
  let mut out := out
  for shift in [24, 16, 8, 0] do out := out.push (n >>> shift).toUInt8
  return out

private def check (src : ByteArray) (pos : Nat) (crc : Bool) (data : ByteArray) :
    Except String Nat := do
  let actual := if crc then (LegacySum.crc32b data).toNat else adler32 data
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
  let crc := flags &&& 0x1000 != 0
  let mut pos ← check src stop crc (src.extract p stop)
  if flags &&& 0x40 != 0 then
    let extra ← readBE src pos 4
    let next := pos + 4 + extra
    if next > src.size then throw malformed
    pos ← check src next crc (src.extract pos next)
  return (flags, pos)

def validBlock (total raw stored : Nat) : Bool :=
  0 < stored && stored ≤ raw && raw ≤ 64 * 1024 * 1024 && total + raw ≤ 256 * 1024 * 1024

theorem validBlock_bounds (total raw stored : Nat) (h : validBlock total raw stored = true) :
    0 < raw ∧ stored ≤ raw ∧ raw ≤ 67108864 ∧ total + raw ≤ 268435456 := by
  simp [validBlock] at h
  omega

private def block (src : ByteArray) (pos flags total raw : Nat) :
    Except String (ByteArray × Nat) := do
  let stored ← readBE src pos 4
  unless validBlock total raw stored do throw "invalid or oversized lzop block"
  let adler := flags &&& 1 != 0
  let crc := flags &&& 256 != 0
  let mut p := pos + 4
  let rawChecks := p
  if adler then p := p + 4
  if crc then p := p + 4
  let packedChecks := p
  let packedAdler := stored < raw && flags &&& 2 != 0
  let packedCRC := stored < raw && flags &&& 512 != 0
  if packedAdler then p := p + 4
  if packedCRC then p := p + 4
  if p + stored > src.size then throw malformed
  let chunk := src.extract p (p + stored)
  let mut atCheck := packedChecks
  if packedAdler then atCheck ← check src atCheck false chunk
  if packedCRC then discard <| check src atCheck true chunk
  let data ← if stored == raw then pure chunk else Lzo.decode chunk raw
  atCheck := rawChecks
  if adler then atCheck ← check src atCheck false data
  if crc then discard <| check src atCheck true data
  return (data, p + stored)

def decode (src : ByteArray) : Except String ByteArray := do
  let (initial, firstBlock) ← header src 0
  let mut flags := initial
  let mut p := firstBlock
  let mut out := ByteArray.empty
  -- Each iteration consumes at least the four-byte size word.
  for _ in [:src.size / 4] do
    let raw ← readBE src p 4
    if raw == 0 then
      if p + 4 == src.size then return out
      let (nextFlags, next) ← header src (p + 4)
      flags := nextFlags
      p := next
    else
      let (data, next) ← block src (p + 4) flags out.size raw
      out := out ++ data
      p := next
  throw malformed

/-- Deterministic 1.03 header, method LZO1X-1 with Adler-32 over plaintext.
Use stored blocks if a match stream would expand the input. -/
def encode (data : ByteArray) : ByteArray := Id.run do
  let fields := ByteArray.mk #[0x10, 0x30, 0x20, 0xa0, 0x09, 0x40, 1, 5, 3, 0, 0, 1,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
  let mut out := push32 (magic ++ fields) (adler32 fields)
  let width := 256 * 1024
  for i in [0:data.size:width] do
    let raw := data.extract i (i + width)
    let compressed := Lzo.encode raw
    let bytes := if compressed.size < raw.size then compressed else raw
    out := push32 (push32 (push32 out raw.size) bytes.size) (adler32 raw) ++ bytes
  return push32 out 0

#guard (decode (encode ByteArray.empty)).toOption == some ByteArray.empty
#guard
  let bytes := "123456789123456789123456789".toUTF8
  let archive := encode bytes
  (decode archive).toOption == some bytes &&
    (decode (archive ++ archive)).toOption == some (bytes ++ bytes) &&
    (decode (archive.set! 10 0)).toOption.isNone &&
    (decode (archive.extract 0 (archive.size - 1))).toOption.isNone

end Lutils.Compression.Lzop
