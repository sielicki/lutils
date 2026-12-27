-- SPDX-License-Identifier: Apache-2.0
/- Usage: cal [-m | --monday] [[MONTH] YEAR]
   Display the current UTC month, a given month, or a year of stacked months.
   Weeks begin on Sunday by default and on Monday with -m or --monday. -/
import Lutils.Shared.Calendar

namespace Lutils

private def printMonth (mondayFirst : Bool) (month year : Nat) : IO Unit := do
  if year == 0 || year > 9999 || month == 0 || month > 12 then
    throw (IO.userError "invalid month or year")
  let title := Calendar.monthName month ++ " " ++ padLeft 4 '0' (toString year)
  let leap := year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
  let sizes := [31, if leap then 29 else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
  let past := year - 1
  -- January 1 of year 1 was a Monday in the proleptic Gregorian calendar.
  let offset := if mondayFirst then 0 else 1
  let weekday := (offset + past + past / 4 - past / 100 + past / 400 + (sizes.take (month - 1)).sum) % 7
  let count := (sizes[month-1]?).getD 0
  let header := if mondayFirst then "Mo Tu We Th Fr Sa Su" else "Su Mo Tu We Th Fr Sa"
  -- util-linux gives the extra space to the left and prints all six weeks.
  let gap := header.length - title.length
  let centered := TextApplet.spaces ((gap + 1) / 2) ++ title ++ TextApplet.spaces (gap / 2)
  putStr (centered ++ "\n" ++ header ++ "\n")
  for week in [:6] do
    let mut row := ""
    for column in [:7] do
      if column != 0 then row := row.push ' '
      let slot := week * 7 + column
      let day := if slot < weekday || slot >= weekday + count then "" else toString (slot - weekday + 1)
      row := row ++ padLeft 2 ' ' day
    putStr (row ++ "\n")

def runCal : Applet := TextApplet.run "cal [-m | --monday] [[MONTH] YEAR]" fun args => do
  let opts ← TextApplet.parse args ["-m", "--monday"] []
  let mondayFirst := opts.has "-m" || opts.has "--monday"
  match opts.operands with
  | [] =>
      let date := Std.Time.PlainDate.ofEpochDay (.ofInt ((← Calendar.now) / 86400))
      printMonth mondayFirst date.month.val.toNat date.year.toInt.toNat
  | [m, y] => printMonth mondayFirst (← TextApplet.natural m) (← TextApplet.natural y)
  | [y] =>
      let year ← TextApplet.natural y
      for month in [1:13] do printMonth mondayFirst month year
  | _ => throw (IO.userError "expected month and year")
  return exitOk

/-- Standalone entry point for `cal`. -/
abbrev CalApplet := AppletTag "cal" runCal

end Lutils
