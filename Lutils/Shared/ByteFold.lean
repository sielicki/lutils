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

theorem foldBytes_append {α : Type} (step : α → UInt8 → α) (acc : α) (a b : ByteArray) :
    foldBytes step acc (a ++ b) = foldBytes step (foldBytes step acc a) b := by
  simp only [foldBytes_eq_foldl, ByteArray.toList_data_append, List.foldl_append]

end Lutils
