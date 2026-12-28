-- SPDX-License-Identifier: Apache-2.0
import ParseIt.Char.Numeric
import ParseIt.Input
import Lutils.Shared.RoundNearest
import Lutils.Shared.TimeUnits

namespace Lutils

/-- Exact milliseconds. Keep the fractional part until each caller applies its rounding policy. -/
structure Duration where
  numerator : Nat
  denominator : Nat
  positive : 0 < denominator

namespace Duration

def rounded (d : Duration) : Nat := roundNearest d.numerator d.denominator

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
      2 * d.numerator < 2 * ms + d.denominator :=
  roundNearest_bounds d.numerator d.positive

open ParseIt ParseIt.Char

private abbrev DurationParser :=
  ParseIt.Parser ParseIt.Error.Trivial ParseIt.CharIterator Char

private def millisPerUnit (suffix : Option Char) : Nat :=
  let seconds := match suffix with
    | some 'm' => TimeUnits.secondsPerMinute
    | some 'h' => TimeUnits.secondsPerHour
    | some 'd' => TimeUnits.secondsPerDay
    | _ => 1
  seconds * TimeUnits.millisPerSecond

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
  return ⟨numer * millisPerUnit suffix, denom, Nat.pow_pos (by decide)⟩

def parse (s : String) : Except String Duration :=
  match durationParser.parseString s with
  | .ok d => .ok d
  | .error _ => .error s!"invalid time interval '{s}'"

#guard ((parse "+.0004s").toOption.map rounded) == some 0
#guard ((parse "+.0004s").toOption.map timeoutMs) == some 1
#guard ((parse "0.0005").toOption.map rounded) == some 1
#guard ((parse "0.00d").toOption.map timeoutMs) == some 0
#guard ((parse "1.5m").toOption.map rounded) == some 90000
#guard ((parse "1.5h").toOption.map rounded) == some 5400000
#guard ((parse "0.5d").toOption.map rounded) == some 43200000
#guard (parse ".s").toOption.isNone
#guard (parse "3ms").toOption.isNone

end Duration
end Lutils
