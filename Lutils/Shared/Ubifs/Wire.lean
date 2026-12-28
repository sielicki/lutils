-- SPDX-License-Identifier: Apache-2.0

namespace Lutils.Ubifs

inductive Error where
  | truncated | overflow | magic | kind | group | reserved | length | checksum | alignment
  | key | name | inode | compression | flags | geometry | reference | index | truncation
  | orphan | signature | version
  deriving BEq, Repr

abbrev Result := Except Error

namespace Wire

inductive Width where
  | u8 | u16 | u32 | u64

def Width.bytes : Width → Nat
  | .u8 => 1
  | .u16 => 2
  | .u32 => 4
  | .u64 => 8

def slice (input : ByteArray) (pos count : Nat) : Result ByteArray :=
  if pos + count ≤ input.size then .ok (input.extract pos (pos + count))
  else .error .truncated

/-- A declared byte count cannot be silently shortened by a clamping extract. -/
theorem slice_bounds {input output : ByteArray} {pos count : Nat}
    (h : slice input pos count = .ok output) :
    pos + count ≤ input.size ∧ output.size = count := by
  unfold slice at h
  split at h
  · cases h
    rw [ByteArray.size_extract]
    omega
  · contradiction

private def unsignedLimit (byteCount : Nat) : Nat := UInt8.size ^ byteCount

private def value : List UInt8 → Nat
  | [] => 0
  | b :: rest => b.toNat + UInt8.size * value rest

private def digits : Nat → Nat → List UInt8
  | 0, _ => []
  | w + 1, n => n.toUInt8 :: digits w (n / UInt8.size)

def readLE (input : ByteArray) (pos : Nat) (w : Width) : Result Nat := do
  let bytes ← slice input pos w.bytes
  return value bytes.data.toList

def writeLE (w : Width) (n : Nat) : Result ByteArray :=
  if n < unsignedLimit w.bytes then .ok ⟨(digits w.bytes n).toArray⟩ else .error .overflow

private theorem digits_size (w n : Nat) : (digits w n).length = w := by
  induction w generalizing n with
  | zero => rfl
  | succ w ih => simp [digits, ih]

private theorem value_digits (w n : Nat) (fits : n < unsignedLimit w) : value (digits w n) = n := by
  unfold unsignedLimit at fits
  induction w generalizing n with
  | zero =>
    change n < 1 at fits
    change 0 = n
    omega
  | succ w ih =>
    rw [Nat.pow_succ] at fits
    rw [digits, value, ih _ ((Nat.div_lt_iff_lt_mul (by decide : 0 < UInt8.size)).mpr fits)]
    exact Nat.mod_add_div n UInt8.size

/-- All four widths preserve the full unsigned range, including high-bit values. -/
theorem read_write (w : Width) (n : Nat) (fits : n < UInt8.size ^ w.bytes) :
    ∃ bytes, writeLE w n = .ok bytes ∧ bytes.size = w.bytes ∧
      readLE bytes 0 w = .ok n := by
  let b := ByteArray.mk (digits w.bytes n).toArray
  have size : b.size = w.bytes := by
    change (digits w.bytes n).toArray.size = _
    simp [digits_size]
  refine ⟨b, ite_eq_left fits, size, ?_⟩
  have entire : slice b 0 w.bytes = .ok b := by
    rw [← size, slice, Nat.zero_add, ite_eq_left (Nat.le_refl _), ByteArray.extract_zero_size]
  rw [readLE, entire]
  change (.ok (value (digits w.bytes n)) : Result Nat) = .ok n
  rw [value_digits _ _ fits]

def zeros (n : Nat) : ByteArray := ⟨Array.replicate n 0⟩

def reserved (input : ByteArray) (pos count : Nat) : Result Unit := do
  let bytes ← slice input pos count
  unless bytes.data.all (· == 0) do throw .reserved

/-- Concatenate fields in on-flash order, propagating the first range error. -/
def fields (parts : List (Result ByteArray)) : Result ByteArray := do
  let mut bytes := ByteArray.empty
  for part in parts do bytes := bytes ++ (← part)
  return bytes

#guard (readLE ⟨#[9, 0x78, 0x56, 0x34, 0xf2]⟩ 1 .u32).toOption == some 0xf2345678
#guard (writeLE .u64 0x80fe010203040506).toOption ==
  some (ByteArray.mk #[6, 5, 4, 3, 2, 1, 0xfe, 0x80])
#guard readLE ⟨#[0, 0]⟩ 1 .u16 matches .error .truncated
#guard readLE (zeros 7) 0 .u64 matches .error .truncated
#guard readLE (zeros 8) (2 ^ 64) .u8 matches .error .truncated
#guard writeLE .u8 256 matches .error .overflow
#guard writeLE .u16 65536 matches .error .overflow
#guard writeLE .u32 (2 ^ 32) matches .error .overflow
#guard writeLE .u64 (2 ^ 64) matches .error .overflow
#guard reserved ⟨#[0, 1]⟩ 0 2 matches .error .reserved

end Wire
end Lutils.Ubifs
