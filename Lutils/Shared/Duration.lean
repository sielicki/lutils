-- SPDX-License-Identifier: Apache-2.0
import ParseIt.Char.Numeric
import ParseIt.Input

namespace Lutils

/-- Exact milliseconds. Keep the fractional part until each caller applies its rounding policy. -/
structure Duration where
  numerator : Nat
  denominator : Nat
  positive : 0 < denominator

namespace Duration

def rounded (d : Duration) : Nat := (d.numerator + d.denominator / 2) / d.denominator

/-- A positive sub-millisecond timeout must not disable the timer. -/
def timeoutMs (d : Duration) : Nat := if d.numerator = 0 then 0 else max 1 d.rounded

theorem timeoutMs_eq_zero_iff (d : Duration) : d.timeoutMs = 0 ↔ d.numerator = 0 := by
  unfold timeoutMs
  split <;> omega

/-- Rounding to the nearest millisecond has at most half a millisecond of error.
Exact ties round up. -/
theorem rounded_bounds (d : Duration) :
    let ms := d.rounded * d.denominator
    2 * ms ≤ 2 * d.numerator + d.denominator ∧
      2 * d.numerator < 2 * ms + d.denominator := by
  have lo : d.rounded * d.denominator ≤ d.numerator + d.denominator / 2 :=
    Nat.div_mul_le_self _ _
  have hi : d.numerator + d.denominator / 2 < (d.rounded + 1) * d.denominator :=
    (Nat.div_lt_iff_lt_mul d.positive).mp (Nat.lt_succ_self d.rounded)
  rw [Nat.add_mul, Nat.one_mul] at hi
  omega

open ParseIt ParseIt.Char

private abbrev DurationParser :=
  ParseIt.Parser ParseIt.Error.Trivial ParseIt.CharIterator Char

/-- Parse the decimal and suffix as one grammar; keep arithmetic exact. -/
private def durationParser : DurationParser Duration := do
  let _ ← option? (char '+')
  let whole ← option? ASCII.parseNat
  let fraction ← option? (char '.' *> takeMany ASCII.digit)
  if whole.isNone && (fraction.map (·.isEmpty)).getD true then
    throwUnexpected
  let digits := fraction.getD #[]
  let denom := 10 ^ digits.size
  let numer := whole.getD 0 * denom + digits.foldl (fun n d => n * 10 + d.val) 0
  let suffix ← option? (char 's' <|> char 'm' <|> char 'h' <|> char 'd')
  endOfInput
  let mult := match suffix with
    | some 'm' => 60_000
    | some 'h' => 3_600_000
    | some 'd' => 86_400_000
    | _ => 1000
  return ⟨numer * mult, denom, Nat.pow_pos (by decide)⟩

def parse (s : String) : Except String Duration :=
  match durationParser.parseString s with
  | .ok d => .ok d
  | .error _ => .error s!"invalid time interval '{s}'"

#guard ((parse "+.0004s").toOption.map rounded) == some 0
#guard ((parse "+.0004s").toOption.map timeoutMs) == some 1
#guard ((parse "0.0005").toOption.map rounded) == some 1
#guard ((parse "0.00d").toOption.map timeoutMs) == some 0
#guard ((parse "1.5m").toOption.map rounded) == some 90000
#guard (parse ".s").toOption.isNone
#guard (parse "3ms").toOption.isNone

end Duration
end Lutils
