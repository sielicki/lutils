-- SPDX-License-Identifier: Apache-2.0
namespace Lutils.Stdbuf.Hook

-- The loader calls these exports before any Lean initialization. Use only
-- unboxed operations and literal constants on the path from each export.
@[export lu_stdbuf_value]
def value (size byte : UInt64) : UInt64 :=
  size * 10 + (byte - 48)

-- States are 0 for empty, 1 for digits, 2 for a single L and 3 for invalid.
-- A decimal append fits exactly when dividing by ten restores the prefix.
@[export lu_stdbuf_step]
def step (state : UInt8) (size byte : UInt64) : UInt8 :=
  if state > 1 then 3
  else if state == 0 && byte == 76 then 2
  else if byte < 48 || byte > 57 then 3
  else if value size byte / 10 == size then 1 else 3

-- Return 0 to leave the stream alone, 1 for unbuffered, 2 for line buffering
-- or 3 for a full buffer of the given size.
@[export lu_stdbuf_mode]
def mode (state output : UInt8) (size limit : UInt64) : UInt8 :=
  if state == 1 then
    if size == 0 then 1 else if size ≤ limit then 3 else 0
  else if state == 2 && output != 0 then 2 else 0

/-- A buffer allocation is requested exactly for positive, representable sizes. -/
theorem full_iff (state output : UInt8) (size limit : UInt64) :
    mode state output size limit = 3 ↔ state = 1 ∧ size ≠ 0 ∧ size ≤ limit := by
  unfold mode
  split
  · split
    · simp_all
    · split <;> simp_all
  · split <;> simp_all

-- Model the constructor's byte loop for proofs and regression cases only.
def scan (state : UInt8) (size : UInt64) : List UInt8 → UInt8 × UInt64
  | [] => (state, size)
  | b :: bs => scan (step state size b.toUInt64) (value size b.toUInt64) bs

/-- A suffix cannot turn an invalid or overflowing prefix back into a size. -/
theorem invalid_suffix (size : UInt64) (bytes : List UInt8) :
    (scan 3 size bytes).1 = 3 := by
  induction bytes generalizing size with
  | nil => rfl
  | cons b bs ih => exact ih (value size b.toUInt64)

private def sample (text : String) (output : UInt8) (limit : UInt64) : UInt8 × UInt64 :=
  let (state, size) := scan 0 0 text.toUTF8.data.toList
  (mode state output size limit, size)

#guard sample "0" 0 1024 == (1, 0)
#guard sample "1024" 0 1024 == (3, 1024)
#guard (sample "1025" 1 1024).1 == 0
#guard (sample "L" 1 1024).1 == 2
#guard (sample "L" 0 1024).1 == 0
#guard ["", "LL", "L0", "1L", "-1", "1K", " 1", "1x2"].all fun s =>
  (sample s 1 1024).1 == 0
#guard sample "18446744073709551615" 1 18446744073709551615 == (3, 18446744073709551615)
#guard (sample "18446744073709551616" 1 18446744073709551615).1 == 0
#guard (sample "184467440737095516160" 1 18446744073709551615).1 == 0

end Lutils.Stdbuf.Hook
