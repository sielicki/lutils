-- SPDX-License-Identifier: Apache-2.0
import Lutils.Seq.Main

namespace Lutils.Printf

/-- Input notation is independent of the output conversion. A leading zero
selects octal and a signed 0x or 0X prefix selects hexadecimal. -/
private def parseInteger (value : String) : Except String Int := do
  let (negative, digits) := match value.toLower.toList.dropWhile isAsciiSpace with
    | '-' :: rest => (true, rest)
    | '+' :: rest => (false, rest)
    | rest => (false, rest)
  let (base, digits) := match digits with
    | '0' :: 'x' :: rest => (16, rest)
    | '0' :: _ => (8, digits)
    | _ => (10, digits)
  if digits.isEmpty then throw s!"invalid integer: '{value}'"
  let mut n := 0
  for c in digits do
    let digit := "0123456789abcdef".toList.idxOf c
    if digit ≥ base then throw s!"invalid integer: '{value}'"
    n := n * base + digit
  return if negative then -Int.ofNat n else Int.ofNat n

/-- Zero padding follows any sign or radix marker. Space padding surrounds the whole number. -/
def integerField (mark digits : String) (width : Nat) (left zero : Bool) : String :=
  let missing := width - (mark.length + digits.length)
  let pad := String.ofList (List.replicate missing (if zero && !left then '0' else ' '))
  if left then mark ++ digits ++ pad
  else if zero then mark ++ pad ++ digits
  else pad ++ mark ++ digits

theorem integerField_length (mark digits : String) (width : Nat) (left zero : Bool) :
    (integerField mark digits width left zero).length = max width (mark.length + digits.length) := by
  cases left <;> cases zero <;> simp [integerField] <;> omega

private def renderInteger (fmt : SeqFormat) (alternate : Bool) (spec : Char) (n : Int) : String :=
  let signed := spec == 'i' || spec == 'd'
  let base := if spec == 'o' then 8 else if spec == 'x' || spec == 'X' then 16 else 10
  let magnitude := if signed then n.natAbs else (UInt64.ofInt n).toNat
  let digits := if magnitude == 0 && fmt.precision == some 0 then ""
                else String.ofList (Nat.toDigits base magnitude)
  let digits := if spec == 'X' then digits.toUpper else digits.toLower
  let digits := padLeft (fmt.precision.getD 0) '0' digits
  let mark :=
    if signed then
      if n < 0 then "-" else if fmt.plus then "+" else if fmt.space then " " else ""
    else if alternate && base == 8 && !digits.startsWith "0" then "0"
    else if alternate && base == 16 && magnitude != 0 then "0".push spec
    else ""
  integerField mark digits fmt.width fmt.left (fmt.zero && fmt.precision.isNone)

/-- Parse literal flags, width and precision. Use the same exact decimal
rounding and sign handling as `seq` for floating-point conversions. -/
def renderNumber (modifiers : List Char) (spec : Char) (value : String) : Except String String := do
  let (flags, rest) := modifiers.span (fun c => "-+ 0#".contains c)
  let (width, rest) := rest.span Char.isDigit
  let width := (String.ofList width).toNat?.getD 0
  let precision : Option Nat ← match rest with
    | [] => pure none
    | ['.'] => pure (some 0)
    | '.' :: digits => do
      let some n := (String.ofList digits).toNat? | throw "invalid precision"
      pure (some n)
    | _ => throw "invalid numeric format"
  if width > maxDecimalScale || precision.getD 0 > maxDecimalScale then
    throw "width or precision too large"
  let alternate := flags.contains '#'
  if alternate && !"oxX".contains spec then throw s!"unsupported conversion %#{spec}"
  let fmt : SeqFormat := {
    leading := "", trailing := "", width, precision
    left := flags.contains '-', plus := flags.contains '+'
    space := flags.contains ' ', zero := flags.contains '0' }
  let value := if value.isEmpty then "0" else value
  if "diuoxX".contains spec then
    return renderInteger fmt alternate spec (← parseInteger value)
  let kind ← match spec with
    | 'f' | 'F' => pure SeqFormatKind.fixed
    | 'e' | 'E' => pure (.scientific (spec == 'E'))
    | 'g' | 'G' => pure (.general (spec == 'G'))
    | _ => throw s!"unsupported conversion %{spec}"
  let some d := parseDecimal value | throw s!"invalid decimal: '{value}'"
  return renderSeqFormat { fmt with kind } d.value d.scale d.negativeZero

#guard (renderNumber [] 'u' "-1").toOption == some "18446744073709551615"
#guard (renderNumber [] 'x' "18446744073709551616").toOption == some "0"

end Lutils.Printf
