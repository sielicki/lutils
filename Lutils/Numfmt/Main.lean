-- SPDX-License-Identifier: Apache-2.0
/- numfmt utility implementation. -/
import Lutils.Numfmt.Format
import Lutils.Shared.ByteUnits
import Lutils.Shared.Cli
import Lutils.Shared.Locale
import Lutils.Shared.RoundUp
import Lutils.Shared.TextApplet

namespace Lutils
namespace Numfmt

private def usage :=
  "numfmt [--from=UNIT] [--to=UNIT] [--format=FMT] [--round=METHOD] [--suffix=SUFFIX] [NUMBER]..."

inductive Units where
  | plain | detect | si | iec | iecI
  deriving BEq

inductive Rounding where
  | up | down | fromZero | towardsZero | nearest

structure Options where
  source : Units := .plain
  target : Units := .plain
  rounding : Rounding := .fromZero
  suffix : String := ""
  fmt : Format := {}
  unicode : Bool := false

private def units (input : Bool) : String → Except String Units
  | "none" => .ok .plain
  | "auto" => if input then .ok .detect else .error "unsupported unit: auto"
  | "si" => .ok .si
  | "iec" => .ok .iec
  | "iec-i" => .ok .iecI
  | other => .error s!"unsupported unit: {other}"

open scoped TextApplet in
def parse (args : List String) (unicode : Bool) : Except String (Options × List String) := do
  let args ← cli% args ["--from" : required, "--to" : required, "--round" : required,
    "--format" : required, "--suffix" : required]
  let source ← units true (args.get "--from" "none")
  let target ← units false (args.get "--to" "none")
  let rounding : Rounding ← match args.get "--round" "from-zero" with
    | "up" => pure Rounding.up
    | "down" => pure .down
    | "from-zero" => pure .fromZero
    | "towards-zero" => pure .towardsZero
    | "nearest" => pure .nearest
    | other => throw s!"unsupported rounding method: {other}"
  let fmt ← parseFormat unicode (args.get "--format" "%f")
  if fmt.grouping && target != .plain then throw "grouping cannot be combined with --to"
  return ({ source, target, rounding, suffix := args.get "--suffix" "", fmt, unicode }, args.operands)

private def symbols := "KMGTPEZYRQ".toList

/-- Input suffixes reset the default output precision, but preserve the exact fraction. -/
private def parseNumber (opts : Options) (raw : String) : Except String (Decimal × Nat) := do
  let raw := ((raw.dropSuffix? opts.suffix).map String.Slice.copy).getD raw
  let (number, suffix) := raw.toList.span fun c => c.isDigit || c == '-' || c == '.'
  let some d := (if number.getLast? == some '.' then none else parseDecimal (String.ofList number))
    | throw s!"invalid number: {quoted opts.unicode raw}"
  let key :: rest := suffix | return (d, d.scale)
  let some index := symbols.idxOf? (if key == 'k' then 'K' else key)
    | throw s!"invalid suffix in input: {quoted opts.unicode raw}"
  if opts.source == .plain then
    throw s!"rejecting suffix in input: {quoted opts.unicode raw} (consider using --from)"
  let binary := opts.source == .iecI || (opts.source == .detect && rest.head? == some 'i')
  if binary && rest.head? != some 'i' then
    throw s!"missing 'i' suffix in input: {quoted opts.unicode raw} (e.g Ki/Mi/Gi)"
  let extra := if binary then rest.tail else rest
  if !extra.isEmpty then
    throw s!"invalid suffix in input {quoted opts.unicode raw}: {quoted opts.unicode (String.ofList extra)}"
  let base := if binary || opts.source == .iec then ByteUnits.binaryStep else ByteUnits.decimalStep
  return ({ d with value := d.value * Int.ofNat base ^ (index + 1) }, 0)

/-- A suffix and the divisor of the exact decimal coefficient. -/
structure Scale where
  factor : Nat
  symbol : String
  positive : 0 < factor

def roundUp (scale : Scale) (n : Nat) : Nat := ceilDiv n scale.factor

/-- The displayed value never understates the input. Its excess is strictly
less than one display increment, for both tenths and whole units. -/
theorem roundUp_bounds (scale : Scale) (n : Nat) :
    n ≤ roundUp scale n * scale.factor ∧
      roundUp scale n * scale.factor < n + scale.factor :=
  ceilDiv_bounds n scale.positive

/-- The switch to whole units occurs just above 9.9, before reaching 10. -/
theorem tenths_lt_100_iff (scale : Scale) (n : Nat) :
    roundUp scale (10 * n) < 100 ↔ 10 * n ≤ 99 * scale.factor :=
  ceilDiv_lt_succ_iff (10 * n) 99 scale.positive

private def Rounding.away (method : Rounding) (negative : Bool) (scale : Scale) (n : Nat) : Bool :=
  match method with
  | .up => !negative
  | .down => negative
  | .fromZero => true
  | .towardsZero => false
  -- Double the remainder to compare with half a unit exactly. Ties go away from zero.
  | .nearest => decide (2 * (n % scale.factor) ≥ scale.factor)

/-- Round the magnitude. For signed inputs, up and down mean toward ±infinity. -/
def roundMagnitude (method : Rounding) (negative : Bool) (scale : Scale) (n : Nat) : Nat :=
  if method.away negative scale n then roundUp scale n else n / scale.factor

/-- Exact unit multiples survive every rounding policy, for either sign. -/
theorem roundMagnitude_exact (method : Rounding) (negative : Bool) (scale : Scale) (n : Nat) :
    roundMagnitude method negative scale (n * scale.factor) = n := by
  unfold roundMagnitude
  split
  · apply Nat.le_antisymm
    · exact Nat.le_of_lt_succ ((ceilDiv_lt_succ_iff (n * scale.factor) n scale.positive).mpr
        (Nat.le_refl _))
    · exact Nat.le_of_mul_le_mul_right (roundUp_bounds scale (n * scale.factor)).1 scale.positive
  · exact Nat.mul_div_cancel n scale.positive

private def symbol (target : Units) (power : Nat) : String :=
  if power == 0 then ""
  else if power == 1 && target == .si then "k"
  else String.singleton (symbols[power - 1]?.getD 'Q') ++ (if target == .iecI then "i" else "")

/-- Compare against whole powers before rounding, including for fractional inputs. -/
private def choose (target : Units) (d : Decimal) (base : Nat) (positive : 0 < base) :
    Scale × Nat := Id.run do
  let mut scale : Scale := ⟨10 ^ d.scale, "", Nat.pow_pos (by decide)⟩
  if target == .plain then return (scale, 0)
  for i in [:symbols.length] do
    if d.value.natAbs < scale.factor * base then return (scale, i)
    scale := ⟨scale.factor * base, symbol target (i + 1), Nat.mul_pos scale.positive positive⟩
  return (scale, symbols.length)

-- Each SI prefix moves the decimal point three places. Limit IEC rounding
-- to the same precision and pad extra requested digits with zeros.
private def placesPerPrefix : Nat := 3

#guard 10 ^ placesPerPrefix == ByteUnits.decimalStep

-- Automatic formatting shows tenths for single-digit scaled values,
-- then whole units once the rounded magnitude reaches ten.
private def tenthsPlaces : Nat := 1
private def wholeUnitThreshold : Nat := 10

private def scaledPlaces (scale : Scale) (power n : Nat) : Option Nat → Nat
  | some p => min p (placesPerPrefix * power)
  | none => if power > 0 && n < wholeUnitThreshold * scale.factor then tenthsPlaces else 0

def formatValue (opts : Options) (raw : String) : Except String String := do
  let (d, inputPlaces) ← parseNumber opts raw
  let n := d.value.natAbs
  let negative := decide (d.value < 0)
  let base := if opts.target == .si then ByteUnits.decimalStep else ByteUnits.binaryStep
  let (scale, power) := choose opts.target d base (by unfold base; split <;> decide)
  let precision := opts.fmt.precision
  let places := if opts.target == .plain then precision.getD inputPlaces
    else scaledPlaces scale power n precision
  let multiplier := 10 ^ places
  let rounded := roundMagnitude opts.rounding negative scale (n * multiplier)
  let render := fun (value digits : Nat) (unit : String) =>
    opts.fmt.render negative value digits (unit ++ opts.suffix)
  -- A carry can cross a unit boundary or remove the last fractional place.
  if opts.target != .plain && rounded ≥ base * multiplier then
    if power == symbols.length then throw "value too large to be printed"
    let digits := precision.getD tenthsPlaces
    return render (10 ^ digits) digits (symbol opts.target (power + 1))
  if precision.isNone && power > 0 && places == tenthsPlaces &&
      rounded == wholeUnitThreshold * multiplier then
    return render wholeUnitThreshold 0 scale.symbol
  let digits := precision.getD places
  return render (rounded * 10 ^ (digits - places)) digits scale.symbol

private def check (args : List String) (raw : String) : Option String := do
  let (opts, _) ← (parse args false).toOption
  (formatValue opts raw).toOption

#guard check ["--suffix", " bytes"] "00042" == some "42 bytes"
#guard check ["--to=si"] "9900" == some "9.9k"
#guard check ["--to=si"] "9901" == some "10k"
#guard check ["--to=si", "--format=%.1f"] "9901" == some "10.0k"
#guard check ["--to=iec", "--format=%.4f"] "1025" == some "1.0010K"
#guard check [] "10.0" == some "10.0"
#guard check ["--to=iec"] "10241" == some "11K"
#guard check ["--to=iec-i", "--suffix=B"] "1023" == some "1023B"
#guard check ["--to=iec-i", "--suffix=B"] "1025" == some "1.1KiB"
#guard (check ["--to=unknown"] "1").isNone
#guard (check ["--to=si"] "no").isNone
#guard check ["--from=iec"] "1.5K" == some "1536"
#guard check ["--from=auto", "--to=si"] "1K" == some "1.0k"
#guard check ["--from=auto", "--suffix=B"] "2MiB" == some "2097152B"
#guard check ["--format=%8f"] "1500" == some "    1500"
#guard check ["--to=si", "--round=down"] "2048" == some "2.0k"
#guard check ["--to=si", "--round=nearest"] "-1250" == some "-1.3k"
#guard check ["--to=si", "--round=up"] "-1250" == some "-1.2k"
#guard check ["--to=si"] "999999" == some "1.0M"
#guard (check ["--from=iec"] "1Ki").isNone
#guard (check ["--from=iec-i"] "1K").isNone
#guard (check ["--round=bad"] "1").isNone

end Numfmt

def runNumfmt : Applet := TextApplet.run Numfmt.usage fun args => do
  let (opts, operands) ← IO.ofExcept (Numfmt.parse args (← unicodeLocale))
  let values ← if operands.isEmpty then wordsOf <$> readStdinText else pure operands
  for raw in values do
    match Numfmt.formatValue opts raw with
    | .ok formatted => putStr (formatted ++ "\n")
    | .error message =>
      reportError "numfmt" message
      return exitUsage
  return exitOk

/-- Standalone entry point for `numfmt`. -/
abbrev NumfmtApplet := AppletTag "numfmt" runNumfmt

end Lutils
