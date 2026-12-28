-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Decimal
import Lutils.Shared.TextArgs

namespace Lutils.Tload

def maxAlarmSeconds : Nat := UInt32.size - 1
abbrev Delay := { n : Nat // 0 < n ∧ n ≤ maxAlarmSeconds }

private def defaultScale : Decimal := { value := 1, scale := 0 }

structure Options where
  scale : Decimal := defaultScale
  delay : Option Delay := none

inductive DigitError where
  | invalid
  | overflow

def appendDigit (n : Nat) (c : Char) : Nat := n * 10 + (c.toNat - '0'.toNat)

/-- Check each prefix so an overflow takes precedence over any later invalid digit. -/
def readDigits (limit n : Nat) : List Char → Except DigitError Nat
  | [] => .ok n
  | c :: rest =>
    if c.isDigit then
      let next := appendDigit n c
      if next ≤ limit then readDigits limit next rest else .error .overflow
    else .error .invalid

private theorem seed_le_fold (digits : List Char) (n : Nat) :
    n ≤ digits.foldl appendDigit n := by
  induction digits generalizing n with
  | nil => exact Nat.le_refl _
  | cons c cs ih =>
    have step : n ≤ appendDigit n c := by unfold appendDigit; omega
    exact Nat.le_trans step (ih _)

/-- The bounded scan accepts exactly the digit sequences whose full decimal value fits. -/
theorem readDigits_iff (limit n result : Nat) (digits : List Char) (bound : n ≤ limit) :
    readDigits limit n digits = .ok result ↔
      digits.all Char.isDigit = true ∧ digits.foldl appendDigit n = result ∧ result ≤ limit := by
  induction digits generalizing n with
  | nil => simp [readDigits]; omega
  | cons c cs ih =>
    simp only [readDigits, List.all_cons, Bool.and_eq_true, List.foldl_cons]
    split
    next valid =>
      split
      next fits =>
        rw [ih _ fits]
        simp [valid]
      next tooBig =>
        constructor
        · intro impossible; contradiction
        · rintro ⟨_, rfl, le⟩
          exact (tooBig (Nat.le_trans (seed_le_fold cs _) le)).elim
    next invalid => simp [invalid]

/-- The magnitude of the most negative signed long exceeds the positive
limit by one. Check this before validating the unsigned alarm interval. -/
private def magnitudeLimit (negative : Bool) : Nat :=
  if negative then Int64.minValue.toInt.natAbs else Int64.maxValue.toInt.toNat

def parseDelay (raw : String) : Except String Delay := do
  let failure := s!"failed to parse argument: '{raw}'"
  let (negative, digits) := match raw.toList.dropWhile isAsciiSpace with
    | '-' :: rest => (true, rest)
    | '+' :: rest => (false, rest)
    | rest => (false, rest)
  if digits.isEmpty then throw failure
  let seconds ← match readDigits (magnitudeLimit negative) 0 digits with
    | .ok n => pure n
    | .error .invalid => throw failure
    | .error .overflow => throw (failure ++ ": Numerical result out of range")
  if negative then throw "delay must be positive integer"
  if pos : 0 < seconds then
    if fits : seconds ≤ maxAlarmSeconds then return ⟨seconds, pos, fits⟩
    throw "too large delay value"
  throw "delay must be positive integer"

def parse (args : List String) : Except String Options := do
  let opts ← TextApplet.parseArgs args [] ["-s", "--scale", "-d", "--delay"]
  let mut scale := defaultScale
  let mut delay := none
  for (key, raw) in opts.options.reverse do
    if key == "-d" || key == "--delay" then
      delay := some (← parseDelay raw)
    else
      let some d := parseDecimal raw | throw "invalid arguments (see --help)"
      if d.value < 0 then throw "invalid arguments (see --help)"
      scale := if d.value == 0 then defaultScale else d
  unless opts.operands.isEmpty do throw "invalid arguments (see --help)"
  return { scale, delay }

private def averagingMinutes := [1, 5, 15]
def maxBarColumns : Nat := 70

/-- Retain both decimal scales until after multiplication. Only complete
columns of the product are drawn. -/
private def scaledColumns (load scale : Decimal) : Nat :=
  let product := load.value.toNat * scale.value.toNat
  let places := load.scale + scale.scale
  product / 10 ^ places

def barWidth (load scale : Decimal) : Fin (maxBarColumns + 1) :=
  ⟨min (scaledColumns load scale) maxBarColumns, Nat.lt_succ_of_le (Nat.min_le_right _ _)⟩

/-- A bar reaches column n exactly when the unrounded product reaches it and it fits. -/
theorem barWidth_iff (load scale : Decimal) (n : Nat) :
    n ≤ (barWidth load scale).val ↔
      n ≤ 70 ∧ n * 10 ^ (load.scale + scale.scale) ≤ load.value.toNat * scale.value.toNat := by
  have h : load.value.toNat * scale.value.toNat / 10 ^ (load.scale + scale.scale) < n ↔
      load.value.toNat * scale.value.toNat < n * 10 ^ (load.scale + scale.scale) :=
    Nat.div_lt_iff_lt_mul (Nat.pow_pos (by decide))
  dsimp [barWidth, maxBarColumns, scaledColumns]
  omega

private def row (scale : Decimal) (minutes : Nat) (avg : String) : Except String String := do
  let some load := parseDecimal avg | throw s!"invalid load: {avg}"
  let bar := String.ofList (List.replicate (barWidth load scale).val '#')
  return s!"{minutes}m {avg} {bar}"

def snapshot (scale : Decimal) (loads : List String) : List (Except String String) :=
  averagingMinutes.zipWith (row scale) loads

#guard ((parse ["-d10", "--delay= +1"]).toOption.bind (·.delay)).map Subtype.val == some 1
#guard ((parseDelay "4294967295").toOption.map Subtype.val) == some 4294967295
#guard match parseDelay "4294967296" with
  | .error msg => msg == "too large delay value"
  | .ok _ => false
#guard (parse ["-d0", "-d1"]).toOption.isNone
#guard (parseDelay "2 ").toOption.isNone
#guard match parseDelay "-9223372036854775808" with
  | .error msg => msg == "delay must be positive integer"
  | .ok _ => false
#guard match parseDelay "9223372036854775808x" with
  | .error msg => msg.endsWith "Numerical result out of range"
  | .ok _ => false
#guard (parse ["-s-1"]).toOption.isNone
#guard ((parse ["-s8", "--scale=0"]).toOption.map (·.scale.value)) == some 1
#guard (snapshot { value := 25, scale := 1 } ["1.2", "0.39", "bad"]).map Except.toOption ==
  [some "1m 1.2 ###", some "5m 0.39 ", none]
#guard (barWidth { value := 999, scale := 0 } defaultScale).val == 70
#guard (snapshot defaultScale ["0", "0", "0", "0"]).map Except.toOption ==
  [some "1m 0 ", some "5m 0 ", some "15m 0 "]
#guard (barWidth { value := 2799, scale := 2 } { value := 25, scale := 1 }).val == 69
#guard (barWidth { value := 2800, scale := 2 } { value := 25, scale := 1 }).val == 70

end Lutils.Tload
