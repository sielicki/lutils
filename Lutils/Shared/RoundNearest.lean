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

/-- Round an exact ratio to the nearest integer. On a tie, choose the even
neighbor, as required by general numeric sorting and procps size display. -/
def roundHalfEven (n d : Nat) : Nat :=
  let q := n / d
  let twiceRest := 2 * (n % d)
  if twiceRest > d ∨ (twiceRest = d ∧ q % 2 = 1) then q + 1 else q

theorem roundHalfEven_half (q : Nat) : roundHalfEven (2 * q + 1) 2 = q + q % 2 := by
  dsimp only [roundHalfEven]
  split <;> omega

#guard [4, 5, 6, 7, 8].map (roundHalfEven · 2) == [2, 2, 3, 4, 4]

end Lutils
