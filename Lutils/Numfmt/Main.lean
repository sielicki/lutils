-- SPDX-License-Identifier: Apache-2.0
/- numfmt utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

namespace Numfmt

/-- A suffix and its divisor. Scaling always starts at the unscaled unit. -/
structure Scale where
  factor : Nat
  symbol : String
  positive : 0 < factor

private def unscaled : Scale := ⟨1, "", by decide⟩

private def choose (n base : Nat) (positive : 0 < base) (symbols : List String)
    (extra : String := "") : Scale := Id.run do
  let mut scale := unscaled
  for symbol in symbols do
    if n < scale.factor * base then break
    scale := ⟨scale.factor * base, symbol ++ extra, Nat.mul_pos scale.positive positive⟩
  return scale

private def selectScale (unit : String) (n : Nat) : Except String Scale :=
  match unit with
  | "none" => .ok unscaled
  | "si" => .ok (choose n 1000 (by decide) ["k", "M", "G", "T", "P", "E"])
  | "iec" | "iec-i" =>
    .ok (choose n 1024 (by decide) ["K", "M", "G", "T", "P", "E"]
      (if unit == "iec-i" then "i" else ""))
  | _ => .error s!"unsupported unit: {unit}"

def roundUp (scale : Scale) (n : Nat) : Nat :=
  (n + scale.factor - 1) / scale.factor

/-- The displayed value never understates the input. Its excess is strictly
less than one display increment, for both tenths and whole units. -/
theorem roundUp_bounds (scale : Scale) (n : Nat) :
    n ≤ roundUp scale n * scale.factor ∧
      roundUp scale n * scale.factor < n + scale.factor := by
  have lo : roundUp scale n * scale.factor ≤ n + scale.factor - 1 :=
    Nat.div_mul_le_self _ _
  have hi : n + scale.factor - 1 < (roundUp scale n + 1) * scale.factor :=
    (Nat.div_lt_iff_lt_mul scale.positive).mp (Nat.lt_succ_self (roundUp scale n))
  rw [Nat.add_mul, Nat.one_mul] at hi
  have := scale.positive
  omega

/-- The switch to whole units occurs just above 9.9, before reaching 10. -/
theorem tenths_lt_100_iff (scale : Scale) (n : Nat) :
    roundUp scale (10 * n) < 100 ↔ 10 * n ≤ 99 * scale.factor := by
  rw [roundUp, Nat.div_lt_iff_lt_mul scale.positive]
  have := scale.positive
  omega

private def render (scale : Scale) (n : Nat) : String :=
  if scale.factor == 1 then toString n
  else
    let tenths := roundUp scale (10 * n)
    if tenths < 100 then s!"{tenths / 10}.{tenths % 10}{scale.symbol}"
    else toString (roundUp scale n) ++ scale.symbol

def formatValue (unit suffix raw : String) : Except String String := do
  let n ← TextApplet.parseNatural raw
  let scale ← selectScale unit n
  return render scale n ++ suffix

#guard (formatValue "none" " bytes" "00042").toOption == some "42 bytes"
#guard (formatValue "si" "" "9900").toOption == some "9.9k"
#guard (formatValue "si" "" "9901").toOption == some "10k"
#guard (formatValue "iec" "" "10241").toOption == some "11K"
#guard (formatValue "iec-i" "B" "1023").toOption == some "1023B"
#guard (formatValue "iec-i" "B" "1025").toOption == some "1.1KiB"
#guard (formatValue "unknown" "" "1").toOption.isNone
#guard (formatValue "si" "" "no").toOption.isNone

end Numfmt

def runNumfmt : Applet := TextApplet.run "numfmt [--to=UNIT] [NUMBER]..." fun args => do
  let opts ← IO.ofExcept (TextApplet.parseArgs args [] ["--to", "--suffix"])
  let formatValue := Numfmt.formatValue (opts.get "--to" "none") (opts.get "--suffix" "")
  let values ← if opts.operands.isEmpty then wordsOf <$> readStdinText else pure opts.operands
  for s in values do
    let formatted ← IO.ofExcept (formatValue s)
    putStr (formatted ++ "\n")
  return exitOk

/-- Standalone entry point for `numfmt`. -/
abbrev NumfmtApplet := AppletTag "numfmt" runNumfmt

end Lutils
