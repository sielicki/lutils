-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except

/- LZO1X version zero as used by lzop. The dictionary is reset for each
block. See https://docs.kernel.org/staging/lzo.html for the opcode table. -/
namespace Lutils.Compression.Lzo

private def invalid := "invalid LZO1X block"

private def byte (src : ByteArray) (pos : Nat) : Except String Nat := do
  let some b := src[pos]? | throw invalid
  return b.toNat

/-- Zero length fields extend the instruction. Each zero byte adds 255,
and the first nonzero byte terminates the extension. -/
private def lengthAt (src : ByteArray) (pos field mask : Nat) : Except String (Nat × Nat) := do
  if field != 0 then return (field, pos)
  for h : i in [pos:src.size] do
    if src[i] != 0 then return (mask + 255 * (i - pos) + src[i].toNat, i + 1)
  throw invalid

structure Match where
  distance : Nat
  count : Nat
  trailing : Nat
  next : Nat

private def matchAt (src : ByteArray) (pos op state : Nat) : Except String Match := do
  if op < 16 then
    let d := 4 * (← byte src pos) + op / 4 + 1
    return if state == 4 then ⟨d + 2048, 3, op % 4, pos + 1⟩ else ⟨d, 2, op % 4, pos + 1⟩
  if op ≥ 64 then
    return ⟨8 * (← byte src pos) + op / 4 % 8 + 1, op / 32 + 1, op % 4, pos + 1⟩
  let mask := if op < 32 then 7 else 31
  let (len, p) ← lengthAt src pos (op &&& mask) mask
  let offset := (← byte src p) + 256 * (← byte src (p + 1))
  let base := if op ≥ 32 then 1 else if op ≥ 24 then 32768 else 16384
  -- The reserved first long distance denotes the end of the block.
  let dist := if base == 16384 && offset / 4 == 0 then 0 else base + offset / 4
  return ⟨dist, len + 2, offset % 4, p + 2⟩

def fits (used limit distance count : Nat) : Bool :=
  0 < distance && distance ≤ used && used + count ≤ limit

theorem match_bounds (used limit distance count : Nat)
    (h : fits used limit distance count = true) (i : Nat) (hi : i < count) :
    used + i - distance < used + i ∧ used + i < limit := by
  simp [fits] at h
  omega

/-- The source of a match advances with the output, including overlaps. -/
private def expand (src : ByteArray) (expected : Nat) : Except String ByteArray := do
  let mut out := ByteArray.empty
  let mut pos := 0
  let mut state := 0
  -- Every instruction consumes at least one byte of input.
  for _ in [:src.size] do
    let op ← byte src pos
    pos := pos + 1
    let mut literals := 0
    if pos == 1 && op > 17 then
      literals := op - 17
    else if op < 16 && state == 0 then
      let (len, next) ← lengthAt src pos op 15
      literals := len + 3
      pos := next
    else
      let m ← matchAt src pos op state
      if m.distance == 0 then
        unless m.next == src.size && m.count == 3 && m.trailing == 0 do throw invalid
        return out
      unless fits out.size expected m.distance m.count do throw invalid
      for _ in [:m.count] do
        let some b := out[out.size - m.distance]? | throw invalid
        out := out.push b
      pos := m.next
      literals := m.trailing
    if pos + literals > src.size || out.size + literals > expected then throw invalid
    for i in [pos:pos + literals] do out := out.push (← byte src i).toUInt8
    state := min literals 4
    pos := pos + literals
  throw invalid

def decode (src : ByteArray) (expected : Nat) : Except String ByteArray :=
  match expand src expected with
  | .ok out => if out.size = expected then .ok out else .error invalid
  | .error e => .error e

theorem decoded_size (src out : ByteArray) (expected : Nat)
    (h : decode src expected = .ok out) : out.size = expected := by
  unfold decode at h
  split at h
  · split at h
    · cases h
      assumption
    · contradiction
  · contradiction

#guard (decode ⟨#[18, 65, 32, 7, 0, 0, 17, 0, 0]⟩ 41).toOption ==
  some (ByteArray.mk (Array.replicate 41 65))
#guard (decode ⟨#[18, 65, 32, 7, 0, 0, 17, 0, 0]⟩ 40).toOption.isNone
#guard (decode ⟨#[18, 65, 64, 0, 17, 0, 0]⟩ 4).toOption == some "AAAA".toUTF8
#guard (decode ⟨#[18, 65, 68, 0, 17, 0, 0]⟩ 4).toOption.isNone
#guard (decode ⟨#[17, 0, 0, 0]⟩ 0).toOption.isNone

private def extension (out : ByteArray) (n : Nat) : ByteArray := Id.run do
  let mut out := out
  for _ in [:(n - 1) / 255] do out := out.push 0
  return out.push ((n - 1) % 255 + 1).toUInt8

theorem extension_exact (n : Nat) (h : 0 < n) :
    255 * ((n - 1) / 255) + ((n - 1) % 255 + 1) = n ∧
      1 ≤ (n - 1) % 255 + 1 ∧ (n - 1) % 255 + 1 ≤ 255 := by omega

private def emitLiterals (out src : ByteArray) (start stop : Nat) : ByteArray := Id.run do
  let n := stop - start
  if n == 0 then return out
  let mut out := out
  if out.isEmpty && n ≤ 238 then out := out.push (17 + n).toUInt8
  else if n ≤ 3 then
    -- The preceding match reserves its low two offset bits for this run.
    let index := out.size - 2
    out := out.set! index (out[index]! ||| n.toUInt8)
  else if n ≤ 18 then out := out.push (n - 3).toUInt8
  else out := extension (out.push 0) (n - 18)
  return out ++ src.extract start stop

private def emitMatch (out : ByteArray) (distance count : Nat) : ByteArray :=
  let out := if count ≤ 33 then out.push (32 + count - 2).toUInt8
             else extension (out.push 32) (count - 33)
  let offset := 4 * (distance - 1)
  (out.push offset.toUInt8).push (offset / 256).toUInt8

/-- Greedy four-byte matches in a 16 KiB window. Only the encoder needs
a dictionary. Hash collisions are checked byte for byte before emission. -/
def encode (src : ByteArray) : ByteArray := Id.run do
  let slots := min (src.size + 1) 16384
  let mut dict := Array.replicate slots 0
  let mut out := ByteArray.empty
  let mut start := 0
  for i in [:src.size - 3] do
    if i < start then continue
    let key := (src[i]!.toNat * 251 * 251 + src[i+1]!.toNat * 251 + src[i+2]!.toNat) % slots
    let prior := dict[key]!
    dict := dict.set! key (i + 1)
    if prior == 0 || i + 1 - prior > 16384 then continue
    let mut count := 0
    for j in [i:src.size] do
      if src[j]! != src[prior - 1 + count]! then break
      count := count + 1
    if count < 4 then continue
    out := emitLiterals out src start i
    out := emitMatch out (i + 1 - prior) count
    start := i + count
  return emitLiterals out src start src.size ++ ByteArray.mk #[17, 0, 0]

#guard ["", "a", "abc", "abcd", "aaaaa", "hello hello hello!", "abababababaXabababababa"].all
  fun s => (decode (encode s.toUTF8) s.toUTF8.size).toOption == some s.toUTF8

end Lutils.Compression.Lzo
