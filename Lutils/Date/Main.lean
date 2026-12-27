-- SPDX-License-Identifier: Apache-2.0
/- date utility implementation. -/
import Lutils.Shared.Calendar

namespace Lutils

open Std.Time

@[extern "lu_date_parts"] private opaque dateParts (value : @& String) : IO String

private def formatDate (seconds : Int) (nanos format : String) : IO String := do
  let day := seconds / 86400
  let date := PlainDate.ofEpochDay (.ofInt day)
  let year := padLeft 4 '0' (toString date.year.toInt)
  let month := padLeft 2 '0' (toString date.month.val)
  let dom := padLeft 2 '0' (toString date.day.val)
  let hour := padLeft 2 '0' (toString (seconds / 3600 % 24))
  let minute := padLeft 2 '0' (toString (seconds / 60 % 60))
  let second := padLeft 2 '0' (toString (seconds % 60))
  let weekdays := ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
  let mut percent := false
  let mut digits := ""
  let mut out := ""
  for c in format.toList do
    if !percent then
      if c == '%' then percent := true else out := out.push c
      continue
    if c.isDigit then
      digits := digits.push c
      continue
    percent := false
    if !digits.isEmpty && c != 'N' then throw (IO.userError "unsupported field width")
    let value ← match c with
      | '%' => pure "%"
      | 'N' =>
          let width := digits.toNat?.getD 9
          if width > 1024 then throw (IO.userError "field width out of range")
          pure ((nanos.take width).copy ++ String.ofList (List.replicate (width - 9) '0'))
      | 'Y' => pure year
      | 'm' => pure month
      | 'd' => pure dom
      | 'H' => pure hour
      | 'M' => pure minute
      | 'S' => pure second
      | 's' => pure (toString seconds)
      | 'F' => pure (year ++ "-" ++ month ++ "-" ++ dom)
      | 'T' => pure (hour ++ ":" ++ minute ++ ":" ++ second)
      | 'Z' => pure "UTC"
      | 'z' => pure "+0000"
      | 'a' => pure <| (weekdays[((day + 4) % 7).toNat]?).getD ""
      | 'b' => pure ((Calendar.monthName date.month.val.toNat).take 3).copy
      | 'e' => pure (padLeft 2 ' ' (toString date.day.val))
      | _ => throw (IO.userError s!"unsupported format: %{c}")
    digits := ""
    out := out ++ value
  if percent then out := out.push '%'
  return out

def runDate : Applet := TextApplet.run "date [-u] [-Iseconds] [-d DATE] [+FORMAT]" fun args => do
  let opts ← TextApplet.parse args ["-u", "--utc", "-Iseconds", "--iso-8601=seconds"] ["-d", "--date"]
  let value := opts.get "-d" (opts.get "--date" "now")
  let [raw, nanos] := (← dateParts value).splitOn " " | throw (IO.userError "invalid timestamp")
  let some seconds := raw.toInt? | throw (IO.userError "invalid timestamp")
  let iso := opts.has "-Iseconds" || opts.has "--iso-8601=seconds"
  if iso && !opts.operands.isEmpty then throw (IO.userError "multiple output formats")
  let format ← match opts.operands with
    | [] => pure (if iso then "%FT%T+00:00" else "%a %b %e %T %Z %Y")
    | [f] => if f.startsWith "+" then pure (f.drop 1).copy else throw (IO.userError "expected +FORMAT")
    | _ => throw (IO.userError "extra operand")
  putStr ((← formatDate seconds nanos format) ++ "\n")
  return exitOk

/-- Standalone entry point for `date`. -/
abbrev DateApplet := AppletTag "date" runDate

end Lutils
