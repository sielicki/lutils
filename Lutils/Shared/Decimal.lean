-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils

/-- A decimal number `value / 10^scale`. -/
structure Decimal where
  value : Int
  scale : Nat
  negativeZero : Bool := false
  deriving Repr

/-- Keep exact decimal operations within a practical allocation bound. -/
def maxDecimalScale : Nat := 10000

/-- Normalize a signed coefficient with an explicit fractional width and exponent.
Keep negative zero separately for commands that preserve its spelling. -/
def Decimal.fromMantissa (negative : Bool) (m places : Nat) (exponent : Int) : Decimal :=
  let signed : Int := if negative then -(m : Int) else m
  { value := signed * 10 ^ (exponent - places).toNat
    scale := ((places : Int) - exponent).toNat
    negativeZero := negative && m == 0 }

/-- Cross-multiply the decimal denominators to express exactness for either exponent sign. -/
theorem Decimal.fromMantissa_exact (negative : Bool) (m places : Nat) (exponent : Int) :
    let d := Decimal.fromMantissa negative m places exponent
    d.value * 10 ^ (places + (-exponent).toNat) =
      (if negative then -(m : Int) else (m : Int)) * 10 ^ (d.scale + exponent.toNat) := by
  dsimp [Decimal.fromMantissa]
  rw [Int.mul_assoc, ← Int.pow_add]
  have align : (exponent - places).toNat + (places + (-exponent).toNat) =
      ((places : Int) - exponent).toNat + exponent.toNat := by omega
  rw [align]

/-- Parse a decimal literal such as `-12`, `0.5`, `.5`, `1e3`, `1.5e-2`. -/
def parseDecimal (s : String) : Option Decimal := do
  let cs := s.toList.dropWhile isAsciiSpace
  let (neg, cs) : Bool × List Char :=
    match cs with
    | '-' :: t => (true, t)
    | '+' :: t => (false, t)
    | _ => (false, cs)
  -- Split off the exponent part.
  let (mantissa, expPart) : List Char × List Char :=
    match cs.idxOf? 'e' with
    | some i => (cs.take i, cs.drop (i + 1))
    | none =>
        match cs.idxOf? 'E' with
        | some i => (cs.take i, cs.drop (i + 1))
        | none => (cs, [])
  let expVal : Int ←
    if expPart.isEmpty && !cs.contains 'e' && !cs.contains 'E' then some 0
    else (String.ofList expPart).toInt?
  let (wholeCs, fracCs) : List Char × List Char :=
    match mantissa.idxOf? '.' with
    | some i => (mantissa.take i, mantissa.drop (i + 1))
    | none => (mantissa, [])
  if wholeCs.isEmpty && fracCs.isEmpty then none
  else if !(wholeCs.all Char.isDigit && fracCs.all Char.isDigit) then none
  else
    let adjustedScale : Int := (fracCs.length : Int) - expVal
    if fracCs.length > maxDecimalScale ||
        adjustedScale > maxDecimalScale || adjustedScale < -(maxDecimalScale : Int) then
      none
    else
      let whole := (String.ofList wholeCs).toNat?.getD 0
      let frac := (String.ofList fracCs).toNat?.getD 0
      let coefficient := whole * 10 ^ fracCs.length + frac
      some (Decimal.fromMantissa neg coefficient fracCs.length expVal)

/-- View `d` at the given (larger or equal) scale. -/
def Decimal.atScale (d : Decimal) (scale : Nat) : Int :=
  d.value * 10 ^ (scale - d.scale)

/-- Increasing precision changes the integer representation without changing the value. -/
theorem Decimal.atScale_exact (d : Decimal) (scale : Nat) (h : d.scale ≤ scale) :
    d.atScale scale * 10 ^ d.scale = d.value * 10 ^ scale := by
  rw [Decimal.atScale, Int.mul_assoc, ← Int.pow_add, Nat.sub_add_cancel h]

#guard (parseDecimal " .5").map (·.atScale 3) == some 500
#guard (parseDecimal "-1.20e3").map (·.value) == some (-1200)
#guard (parseDecimal "+1.20E-2").map (fun d => (d.value, d.scale)) == some (120, 4)
#guard (parseDecimal "-0.00").map (fun d => (d.negativeZero, d.scale)) == some (true, 2)
#guard (parseDecimal "1e-10000").map (·.scale) == some maxDecimalScale
#guard (parseDecimal "1e10001").isNone
#guard (parseDecimal "1.2.3").isNone
#guard (parseDecimal "1e").isNone

end Lutils
