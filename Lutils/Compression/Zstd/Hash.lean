-- SPDX-License-Identifier: Apache-2.0

/- RFC 8878 §3.1.1, content checksum. XXH64 algorithm specification:
   https://github.com/Cyan4973/xxHash/blob/dev/doc/xxhash_spec.md#xxh64-algorithm-description -/
namespace Lutils.Compression.Zstd

private def prime1 : UInt64 := 0x9e3779b185ebca87
private def prime2 : UInt64 := 0xc2b2ae3d27d4eb4f
private def prime3 : UInt64 := 0x165667b19e3779f9
private def prime4 : UInt64 := 0x85ebca77c2b2ae63
private def prime5 : UInt64 := 0x27d4eb2f165667c5

@[inline] private def rotate (x n : UInt64) : UInt64 :=
  (x <<< n) ||| (x >>> (64 - n))

@[inline] private def load32 (data : ByteArray) (i : Nat) (h : i + 4 ≤ data.size) : UInt64 :=
  (data[i]'(by omega)).toUInt64 ||| ((data[i + 1]'(by omega)).toUInt64 <<< 8) |||
    ((data[i + 2]'(by omega)).toUInt64 <<< 16) ||| ((data[i + 3]'(by omega)).toUInt64 <<< 24)

@[inline] private def load64 (data : ByteArray) (i : Nat) (h : i + 8 ≤ data.size) : UInt64 :=
  load32 data i (by omega) ||| (load32 data (i + 4) (by omega) <<< 32)

@[inline] private def round (acc word : UInt64) : UInt64 :=
  rotate (acc + word * prime2) 31 * prime1

private def merge (acc lane : UInt64) : UInt64 :=
  (acc ^^^ round 0 lane) * prime1 + prime4

-- Each full stripe updates four independent lanes. Return the first unconsumed byte.
private def stripes (data : ByteArray) (i : Nat) (a b c d : UInt64) : Nat × UInt64 :=
  if h : i + 32 ≤ data.size then
    stripes data (i + 32)
      (round a (load64 data i (by omega)))
      (round b (load64 data (i + 8) (by omega)))
      (round c (load64 data (i + 16) (by omega)))
      (round d (load64 data (i + 24) (by omega)))
  else
    let sum := rotate a 1 + rotate b 7 + rotate c 12 + rotate d 18
    (i, merge (merge (merge (merge sum a) b) c) d)
termination_by data.size - i
decreasing_by omega

private def finish (data : ByteArray) (i : Nat) (acc : UInt64) : UInt32 :=
  if h : i + 8 ≤ data.size then
    let x := acc ^^^ round 0 (load64 data i h)
    finish data (i + 8) (rotate x 27 * prime1 + prime4)
  else if h : i + 4 ≤ data.size then
    let x := acc ^^^ (load32 data i h * prime1)
    finish data (i + 4) (rotate x 23 * prime2 + prime3)
  else if h : i < data.size then
    let x := acc ^^^ (data[i].toUInt64 * prime5)
    finish data (i + 1) (rotate x 11 * prime1)
  else
    let x := (acc ^^^ (acc >>> 33)) * prime2
    let y := (x ^^^ (x >>> 29)) * prime3
    (y ^^^ (y >>> 32)).toUInt32
termination_by data.size - i
decreasing_by all_goals omega

/-- Low 32 bits of seed-zero XXH64 for one decoded frame. Earlier frames in
the same output buffer are excluded without copying the current frame. -/
def checksum (data : ByteArray) (start : Nat) : UInt32 :=
  let len := data.size - start
  let (i, acc) := if len < 32 then (start, prime5)
    else stripes data start (prime1 + prime2) prime2 0 (0 - prime1)
  finish data i (acc + len.toUInt64)

theorem checksum_of_size_le (data : ByteArray) (start : Nat) (h : data.size ≤ start) :
    checksum data start = 0x51d8e999 := by
  unfold checksum
  rw [Nat.sub_eq_zero_of_le h]
  change finish data start (prime5 + (0 : Nat).toUInt64) = _
  rw [finish]
  split
  · omega
  split
  · omega
  split
  · omega
  · decide

#guard checksum ByteArray.empty 0 == 0x51d8e999
#guard checksum "abc".toUTF8 0 == 0xad770999
#guard checksum "skip:hello".toUTF8 5 == 0x889f6da3
#guard checksum "The quick brown fox jumps over the lazy dog".toUTF8 0 == 0x1fda71bc

#guard (let frame := "The quick brown fox jumps over the lazy dog".toUTF8
        let body := frame ++ frame
        checksum (frame ++ body) frame.size == checksum body 0)

end Lutils.Compression.Zstd
