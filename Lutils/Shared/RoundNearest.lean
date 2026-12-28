-- SPDX-License-Identifier: Apache-2.0
namespace Lutils

/-- Round a nonnegative ratio to the nearest integer, breaking ties upward.
Adding half a divisor before truncating keeps the calculation exact. -/
def roundNearest (n d : Nat) : Nat := (n + d / 2) / d

/-- The error is at most half a unit. The strict bound rules out rounding a tie down. -/
theorem roundNearest_bounds (n : Nat) {d : Nat} (positive : 0 < d) :
    2 * (roundNearest n d * d) ≤ 2 * n + d ∧ 2 * n < 2 * (roundNearest n d * d) + d := by
  have lo : roundNearest n d * d ≤ n + d / 2 := Nat.div_mul_le_self _ _
  have hi : n + d / 2 < (roundNearest n d + 1) * d :=
    (Nat.div_lt_iff_lt_mul positive).mp (Nat.lt_succ_self (roundNearest n d))
  rw [Nat.add_mul, Nat.one_mul] at hi
  omega

/-- Rounding cannot exceed an integral upper bound on the exact ratio. -/
theorem roundNearest_le (n limit : Nat) {d : Nat} (positive : 0 < d) (h : n ≤ limit * d) :
    roundNearest n d ≤ limit := by
  apply Nat.le_of_lt_succ
  rw [roundNearest, Nat.div_lt_iff_lt_mul positive, Nat.succ_mul]
  omega

#guard [14, 15, 16].map (roundNearest · 10) == [1, 2, 2]
#guard [7, 8].map (roundNearest · 5) == [1, 2]

end Lutils
