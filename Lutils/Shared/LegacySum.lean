-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common
import Lutils.Shared.ByteFold
import Lutils.Shared.ByteUnits
import Lutils.Shared.RoundUp

namespace Lutils.LegacySum

/-- One byte of the POSIX `cksum` CRC: polynomial `0x04c11db7`, MSB first. -/
def crcStep (crc : UInt32) (byte : UInt8) : UInt32 := Id.run do
  let mut c := crc ^^^ (UInt32.ofNat byte.toNat <<< 24)
  for _ in [0:8] do
    c := if c &&& 0x80000000 != 0 then (c <<< 1) ^^^ 0x04c11db7 else c <<< 1
  return c

/-- The POSIX `cksum` CRC. The message length is fed in little-endian after
the data, and the final value is complemented; empty input gives `2^32 - 1`. -/
def cksumCrc (data : ByteArray) : UInt32 := Id.run do
  let mut crc : UInt32 := 0
  for byte in data do
    crc := crcStep crc byte
  let mut len := data.size
  while 0 < len do
    crc := crcStep crc (UInt8.ofNat len)
    len := len >>> 8
  return ~~~crc

/-- One byte of the reflected CRC-32 used by `zlib` (GNU `crc32b`). -/
def crc32bStep (crc : UInt32) (byte : UInt8) : UInt32 := Id.run do
  let mut c := crc ^^^ UInt32.ofNat byte.toNat
  for _ in [0:8] do
    c := if c &&& 1 != 0 then (c >>> 1) ^^^ 0xedb88320 else c >>> 1
  return c

/-- Continue a reflected CRC before the final complement. -/
def crc32bUpdate (crc : UInt32) (data : ByteArray) : UInt32 :=
  foldBytes crc32bStep crc data

def crc32b (data : ByteArray) : UInt32 := ~~~(crc32bUpdate 0xffffffff data)

/-- Chunk boundaries, including empty chunks, cannot change the checksum. -/
theorem crc32b_partition (chunks : List ByteArray) :
    ~~~(chunks.foldl crc32bUpdate 0xffffffff) =
      crc32b (chunks.foldr (· ++ ·) ByteArray.empty) := by
  have invariant (seed : UInt32) :
      chunks.foldl crc32bUpdate seed =
        crc32bUpdate seed (chunks.foldr (· ++ ·) ByteArray.empty) := by
    induction chunks generalizing seed with
    | nil => simp [crc32bUpdate, foldBytes_eq_foldl]
    | cons head tail ih =>
      rw [List.foldl_cons, ih, List.foldr_cons]
      exact (foldBytes_append crc32bStep seed head _).symm
  exact congrArg (fun c : UInt32 => ~~~c) (invariant 0xffffffff)

#guard crc32b ByteArray.empty == 0
#guard crc32b "123456789".toUTF8 == 0xcbf43926
#guard ~~~(["123".toUTF8, ByteArray.empty, "456789".toUTF8].foldl crc32bUpdate 0xffffffff) == 0xcbf43926

private def checksumBits : Nat := 16
private def checksumMask : Nat := (1 <<< checksumBits) - 1

/-- The historic BSD checksum: rotate the 16-bit sum right before adding
each byte, so byte order matters. -/
def bsdChecksum (data : ByteArray) : Nat := Id.run do
  let mut sum : Nat := 0
  for byte in data do
    sum := (sum >>> 1) + ((sum &&& 1) <<< (checksumBits - 1))
    sum := (sum + byte.toNat) &&& checksumMask
  return sum

private def fold16 (sum : Nat) : Nat :=
  (sum &&& checksumMask) + (sum >>> checksumBits)

/-- The System V checksum: the byte sum folded down to 16 bits twice. -/
def sysvChecksum (data : ByteArray) : Nat := Id.run do
  let mut sum : Nat := 0
  for byte in data do
    sum := sum + byte.toNat
  return fold16 (fold16 sum)

#guard bsdChecksum (ByteArray.mk #[1, 0]) == 0x8000
-- A byte sum of 0x1ffff carries again after the first fold.
#guard sysvChecksum (ByteArray.mk ((Array.replicate 514 0xff).push 1)) == 1

/-- Both formats count a partial final block. BSD uses KiB and System V uses 512 bytes. -/
def bsdBlocks (size : Nat) : Nat := ceilDiv size ByteUnits.bytesPerKiB

def sysvBlocks (size : Nat) : Nat := ceilDiv size ByteUnits.blockBytes

theorem bsdBlocks_empty : bsdBlocks 0 = 0 := rfl

theorem sysvBlocks_empty : sysvBlocks 0 = 0 := rfl

theorem bsdBlocks_bounds (size : Nat) :
    size ≤ bsdBlocks size * 1024 ∧ bsdBlocks size * 1024 < size + 1024 :=
  ceilDiv_bounds size (d := ByteUnits.bytesPerKiB) (by decide)

theorem sysvBlocks_bounds (size : Nat) :
    size ≤ sysvBlocks size * 512 ∧ sysvBlocks size * 512 < size + 512 :=
  ceilDiv_bounds size (d := ByteUnits.blockBytes) (by decide)

#guard [0, 1, 1023, 1024, 1025].map bsdBlocks == [0, 1, 1, 1, 2]
#guard [0, 1, 511, 512, 513].map sysvBlocks == [0, 1, 1, 1, 2]

/-- GNU's BSD line: zero-padded 5-digit checksum, right-aligned block count. -/
def renderBsd (data : ByteArray) (name : Option String) (zero : Bool) : String :=
  let body := s!"{padLeft 5 '0' (toString (bsdChecksum data))} {padLeft 5 ' ' (toString (bsdBlocks data.size))}"
  (match name with
   | some n => body ++ " " ++ n
   | none => body) ++ if zero then "\x00" else "\n"

/-- GNU's System V line: both numbers in plain decimal. -/
def renderSysv (data : ByteArray) (name : Option String) (zero : Bool) : String :=
  let body := s!"{sysvChecksum data} {sysvBlocks data.size}"
  (match name with
   | some n => body ++ " " ++ n
   | none => body) ++ if zero then "\x00" else "\n"

end Lutils.LegacySum
