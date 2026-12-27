-- SPDX-License-Identifier: Apache-2.0

namespace Lutils

/-- For positive `d`, the number of units of size `d` needed to cover `n`. -/
def ceilDiv (n d : Nat) : Nat := (n + d - 1) / d

theorem ceilDiv_lt_succ_iff (n k : Nat) {d : Nat} (positive : 0 < d) :
    ceilDiv n d < k + 1 ↔ n ≤ k * d := by
  rw [ceilDiv, Nat.div_lt_iff_lt_mul positive, Nat.succ_mul]
  omega

theorem ceilDiv_bounds (n : Nat) {d : Nat} (positive : 0 < d) :
    n ≤ ceilDiv n d * d ∧ ceilDiv n d * d < n + d := by
  refine ⟨(ceilDiv_lt_succ_iff n _ positive).mp (Nat.lt_succ_self _), ?_⟩
  unfold ceilDiv
  have := Nat.div_mul_le_self (n + d - 1) d
  omega

#guard ceilDiv 0 7 == 0
#guard ceilDiv 14 7 == 2
#guard ceilDiv 15 7 == 3

end Lutils
