-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Decimal
import Lutils.Shared.TextArgs

namespace Lutils.Numfmt

structure Format where
  before : String := ""
  after : String := ""
  width : Nat := 0
  left : Bool := false
  zero : Bool := false
  precision : Option Nat := none
  grouping : Bool := false

/-- Find the next directive, skipping escaped percent signs. -/
private def literal (acc : String) : List Char → String × Option (List Char)
  | [] => (acc, none)
  | '%' :: '%' :: rest => literal (acc.push '%') rest
  | '%' :: rest => (acc, some rest)
  | c :: rest => literal (acc.push c) rest

def quoted (unicode : Bool) (s : String) : String :=
  if unicode then s!"‘{s}’" else s!"'{s}'"

/-- A single fixed-point directive with optional padding and precision. -/
def parseFormat (unicode : Bool) (raw : String) : Except String Format := do
  let (before, some body) := literal "" raw.toList
    | throw s!"format {quoted unicode raw} has no % directive"
  let (flags, body) := body.span fun c => c == '0' || c == ' ' || c == '\''
  let left := body.head? == some '-'
  let (digits, rest) := (if left then body.tail else body).span Char.isDigit
  let width := (String.ofList digits).toNat?.getD 0
  if rest.isEmpty then throw s!"format {quoted unicode raw} ends in %"
  let (precision, rest) := match rest with
    | '.' :: tail =>
      let (places, rest) := tail.span Char.isDigit
      (some ((String.ofList places).toNat?.getD 0), rest)
    | _ => (none, rest)
  let 'f' :: tail := rest
    | throw s!"invalid format {quoted unicode raw}, directive must be %[0]['][-][N][.][N]f"
  let (after, none) := literal "" tail
    | throw s!"format {quoted unicode raw} has too many % directives"
  if width > TextApplet.maxLayoutDimension || precision.getD 0 > maxDecimalScale then
    throw "format out of range"
  return { before, after, width, left, precision, zero := flags.contains '0' && !left,
           grouping := flags.contains '\'' }

/-- Space padding includes the unit, but zero padding applies to the signed number alone. -/
def Format.render (fmt : Format) (negative : Bool) (n places : Nat) (unit : String) : String :=
  let digits := padLeft (places + 1) '0' (toString n)
  let body := if places == 0 then digits else
    (digits.dropEnd places).copy ++ "." ++ (digits.drop (digits.length - places)).copy
  let sign := if negative && n != 0 then "-" else ""
  let padded := if fmt.zero then sign ++ padLeft (fmt.width - sign.length) '0' body ++ unit
    else
      let value := sign ++ body ++ unit
      if fmt.left then value ++ String.ofList (List.replicate (fmt.width - value.length) ' ')
      else padLeft fmt.width ' ' value
  fmt.before ++ padded ++ fmt.after

#guard (parseFormat false "%f%f").toOption.isNone
#guard (parseFormat false "%g").toOption.isNone
#guard (parseFormat false "%.10001f").toOption.isNone
#guard (parseFormat false "%1048576.10000f").toOption.isSome
#guard (parseFormat false "%1048577f").toOption.isNone

end Lutils.Numfmt
