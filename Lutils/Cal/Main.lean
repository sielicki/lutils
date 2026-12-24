/- cal utility implementation. -/
import Lutils.Shared.Calendar

namespace Lutils

private def printMonth (month year : Nat) : IO Unit := do
  if year == 0 || year > 9999 || month == 0 || month > 12 then
    throw (IO.userError "invalid month or year")
  let title := Calendar.monthName month ++ " " ++ toString year
  let leap := year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
  let sizes := [31, if leap then 29 else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
  let past := year - 1
  -- January 1 of year 1 was a Monday in the proleptic Gregorian calendar.
  let weekday := (1 + past + past / 4 - past / 100 + past / 400 + (sizes.take (month - 1)).sum) % 7
  let count := (sizes[month-1]?).getD 0
  putStr (TextApplet.spaces ((20 - title.length) / 2) ++ title ++ "\nSu Mo Tu We Th Fr Sa\n")
  let mut row := TextApplet.spaces (3 * weekday)
  for i in [:count] do
    row := row ++ padLeft 2 ' ' (toString (i + 1))
    if (weekday + i) % 7 == 6 || i + 1 == count then
      putStr (row ++ "\n")
      row := ""
    else
      row := row.push ' '

def runCal : Applet := TextApplet.run "cal [MONTH YEAR]" fun args => do
  match args with
  | [] =>
      let date := Std.Time.PlainDate.ofEpochDay (.ofInt ((← Calendar.now) / 86400))
      printMonth date.month.val.toNat date.year.toInt.toNat
  | [m, y] => printMonth (← TextApplet.natural m) (← TextApplet.natural y)
  | [y] =>
      let year ← TextApplet.natural y
      for month in [1:13] do printMonth month year
  | _ => throw (IO.userError "expected month and year")
  return exitOk

/-- Multicall registration for `cal`. -/
abbrev CalApplet := AppletTag "cal" runCal

end Lutils
