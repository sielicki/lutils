-- SPDX-License-Identifier: Apache-2.0
namespace Lutils.Stdbuf.Hook

-- The loader calls these exports before any Lean initialization. Local
-- notation expands to unboxed literals without reading module globals.
local notation "asciiZero" => (48 : UInt64)
local notation "decimalRadix" => (10 : UInt64)

local notation "emptyState" => (0 : UInt8)
local notation "digitsState" => (1 : UInt8)
local notation "lineState" => (2 : UInt8)
local notation "invalidState" => (3 : UInt8)

@[export lu_stdbuf_value]
def value (size byte : UInt64) : UInt64 :=
  size * decimalRadix + (byte - asciiZero)

-- A decimal append fits exactly when dividing by ten restores the prefix.
@[export lu_stdbuf_step]
def step (state : UInt8) (size byte : UInt64) : UInt8 :=
  let asciiNine : UInt64 := 57
  let asciiL : UInt64 := 76
  if state > digitsState then invalidState
  else if state == emptyState && byte == asciiL then lineState
  else if byte < asciiZero || byte > asciiNine then invalidState
  else if value size byte / decimalRadix == size then digitsState else invalidState

-- Return codes consumed by the constructor in native/stdbuf.cpp.
local notation "unchanged" => (0 : UInt8)
local notation "unbuffered" => (1 : UInt8)
local notation "lineBuffered" => (2 : UInt8)
local notation "fullyBuffered" => (3 : UInt8)

@[export lu_stdbuf_mode]
def mode (state output : UInt8) (size limit : UInt64) : UInt8 :=
  if state == digitsState then
    if size == 0 then unbuffered else if size ≤ limit then fullyBuffered else unchanged
  else if state == lineState && output != 0 then lineBuffered else unchanged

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
  let (state, size) := scan emptyState 0 text.toUTF8.data.toList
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
