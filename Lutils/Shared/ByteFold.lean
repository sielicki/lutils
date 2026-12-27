-- SPDX-License-Identifier: Apache-2.0

namespace Lutils

/-- Traverse the packed input directly. The list view is used only in proofs. -/
@[specialize] private def foldBytesFrom {α : Type} (step : α → UInt8 → α)
    (bytes : ByteArray) (acc : α) (i : Nat) : α :=
  if h : i < bytes.size then foldBytesFrom step bytes (step acc bytes[i]) (i + 1) else acc
termination_by bytes.size - i
decreasing_by omega

@[inline] def foldBytes {α : Type} (step : α → UInt8 → α) (acc : α) (bytes : ByteArray) : α :=
  foldBytesFrom step bytes acc 0

private theorem foldBytesFrom_eq_drop {α : Type} (step : α → UInt8 → α)
    (bytes : ByteArray) (acc : α) (i : Nat) :
    foldBytesFrom step bytes acc i = (bytes.data.toList.drop i).foldl step acc := by
  rw [foldBytesFrom]
  split
  next h =>
    have valid : i < bytes.data.toList.length := by simpa using h
    rw [foldBytesFrom_eq_drop step bytes _ (i + 1), List.drop_eq_getElem_cons valid]
    simp [ByteArray.getElem_eq_getElem_data]
  next h =>
    have done : bytes.data.toList.length ≤ i := by simpa using Nat.le_of_not_lt h
    simp [List.drop_of_length_le done]
termination_by bytes.size - i
decreasing_by omega

theorem foldBytes_eq_foldl {α : Type} (step : α → UInt8 → α) (acc : α) (bytes : ByteArray) :
    foldBytes step acc bytes = bytes.data.toList.foldl step acc := by
  simpa [foldBytes] using foldBytesFrom_eq_drop step bytes acc 0

/-- An invariant can depend on both the accumulator and the number of bytes consumed. -/
theorem foldBytes_invariant {α : Type} (step : α → UInt8 → α) (acc : α) (bytes : ByteArray)
    (inv : Nat → α → Prop) (init : inv 0 acc)
    (preserve : ∀ n s b, inv n s → inv (n + 1) (step s b)) :
    inv bytes.size (foldBytes step acc bytes) := by
  have aux (xs : List UInt8) (n : Nat) (s : α) (h : inv n s) :
      inv (n + xs.length) (xs.foldl step s) := by
    induction xs generalizing n s with
    | nil => exact h
    | cons b bs ih =>
      rw [List.foldl_cons, List.length_cons, ← Nat.add_assoc, Nat.add_right_comm n bs.length 1]
      exact ih (n + 1) _ (preserve n s b h)
  rw [foldBytes_eq_foldl]
  simpa using aux bytes.data.toList 0 acc init

theorem foldBytes_append {α : Type} (step : α → UInt8 → α) (acc : α) (a b : ByteArray) :
    foldBytes step acc (a ++ b) = foldBytes step (foldBytes step acc a) b := by
  simp only [foldBytes_eq_foldl, ByteArray.toList_data_append, List.foldl_append]

end Lutils
