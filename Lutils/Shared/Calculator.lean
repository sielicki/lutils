-- SPDX-License-Identifier: Apache-2.0
namespace Lutils.Calculator

/-- Both calculators bound the work of integer exponentiation. -/
def maxExponent : Nat := 100_000

def validExponent (n : Int) : Bool := 0 ≤ n && n ≤ maxExponent

/-- Conversion to a natural power preserves the accepted exponent exactly. -/
theorem validExponent_toNat (n : Int) (h : validExponent n = true) :
    (n.toNat : Int) = n ∧ n.toNat ≤ maxExponent := by
  simp only [validExponent, Bool.and_eq_true, decide_eq_true_eq] at h
  omega

#guard !validExponent (-1) && validExponent 0 && validExponent 100000 && !validExponent 100001

end Lutils.Calculator
