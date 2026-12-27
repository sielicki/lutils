-- SPDX-License-Identifier: Apache-2.0
/- Usage: cal [-m | --monday] [[MONTH] YEAR]
   Display the current UTC month, a given month, or a year of stacked months.
   Weeks begin on Sunday by default and on Monday with -m or --monday. -/
import Lutils.Shared.Calendar
import Lutils.Shared.Cli

namespace Lutils
namespace Cal

structure Period where
  year : Nat
  months : List Nat
  deriving DecidableEq

private def checkedPeriod (year : Nat) (month : Option Nat := none) : Except String Period := do
  if year == 0 || year > 9999 then throw "invalid month or year"
  match month with
  | none => return ⟨year, List.range' 1 12⟩
  | some m =>
    if m == 0 || m > 12 then throw "invalid month or year"
    return ⟨year, [m]⟩

open scoped TextApplet in
/-- Leave the period unspecified until the caller reads the clock. -/
def options (args : List String) : Except String (Bool × Option Period) := do
  let opts ← cli% args ["-m", "--monday"]
  let period ← match opts.operands with
    | [] => pure none
    | [y] => do some <$> checkedPeriod (← TextApplet.parseNatural y)
    | [m, y] => do
      let month ← TextApplet.parseNatural m
      some <$> checkedPeriod (← TextApplet.parseNatural y) (some month)
    | _ => throw "expected month and year"
  return (opts.has "-m" || opts.has "--monday", period)

def current (seconds : Int) : Except String Period :=
  let date := Std.Time.PlainDate.ofEpochDay (.ofInt (seconds / 86400))
  checkedPeriod date.year.toInt.toNat (some date.month.val.toNat)

private def monthSizes (year : Nat) : List Nat :=
  let leap := year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
  [31, if leap then 29 else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]

structure Grid where
  weekday : Nat
  days : Nat
  deriving BEq

def grid (mondayFirst : Bool) (month year : Nat) : Grid :=
  let sizes := monthSizes year
  let past := year - 1
  -- January 1 of year 1 was a Monday in the proleptic Gregorian calendar.
  let offset := if mondayFirst then 0 else 1
  let weekday := (offset + past + past / 4 - past / 100 + past / 400 + (sizes.take (month - 1)).sum) % 7
  ⟨weekday, (sizes[month - 1]?).getD 0⟩

/-- A Gregorian cycle preserves both the start weekday and the month length. -/
theorem grid_cycle (mondayFirst : Bool) (month year : Nat) (h : 0 < year) :
    grid mondayFirst month (year + 400) = grid mondayFirst month year := by
  have sizes : monthSizes (year + 400) = monthSizes year := by
    unfold monthSizes
    rw [show (year + 400) % 4 = year % 4 by omega,
        show (year + 400) % 100 = year % 100 by omega,
        show (year + 400) % 400 = year % 400 by omega]
  simp only [grid, sizes]
  congr 1
  omega

def Grid.day? (g : Grid) (slot : Nat) : Option Nat :=
  if g.weekday ≤ slot ∧ slot < g.weekday + g.days then some (slot - g.weekday + 1)
  else none

/-- Every day has exactly one slot, with blanks before and after the month. -/
theorem Grid.day?_eq_some_iff (g : Grid) (slot day : Nat) :
    g.day? slot = some day ↔ 1 ≤ day ∧ day ≤ g.days ∧ slot + 1 = g.weekday + day := by
  unfold Grid.day?
  split <;> simp <;> omega

def Grid.row (g : Grid) (week : Nat) : String :=
  let cells := (List.range 7).map fun column =>
    let day := g.day? (week * 7 + column)
    padLeft 2 ' ' ((day.map toString).getD "")
  " ".intercalate cells

def heading (mondayFirst : Bool) (month year : Nat) : String :=
  let title := Calendar.monthName month ++ " " ++ padLeft 4 '0' (toString year)
  let header := if mondayFirst then "Mo Tu We Th Fr Sa Su" else "Su Mo Tu We Th Fr Sa"
  -- util-linux gives the extra space to the left.
  let gap := header.length - title.length
  let centered := TextApplet.spaces ((gap + 1) / 2) ++ title ++ TextApplet.spaces (gap / 2)
  centered ++ "\n" ++ header ++ "\n"

#guard options ["-m"] = .ok (true, none)
#guard options ["--monday", "2", "2000"] = .ok (true, some ⟨2000, [2]⟩)
#guard options ["2024"] = .ok (false, some ⟨2024, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]⟩)
#guard options ["0"] = .error "invalid month or year"
#guard options ["13", "2000"] = .error "invalid month or year"
#guard options ["13", "bad"] = .error "invalid number: 'bad'"
#guard options ["--", "-m"] = .error "invalid number: '-m'"
#guard options ["1", "2", "3"] = .error "expected month and year"
#guard current (-1) = .ok ⟨1969, [12]⟩
#guard grid false 2 1900 == ⟨4, 28⟩
#guard (grid true 2 2000).row 4 == "28 29" ++ TextApplet.spaces 15
#guard (grid false 1 2000).row 5 == "30 31" ++ TextApplet.spaces 15

end Cal

def runCal : Applet := TextApplet.run "cal [-m | --monday] [[MONTH] YEAR]" fun args => do
  let (mondayFirst, requested) ← IO.ofExcept (Cal.options args)
  let period ← match requested with
    | some period => pure period
    | none => do IO.ofExcept (Cal.current (← Calendar.now))
  for month in period.months do
    putStr (Cal.heading mondayFirst month period.year)
    let grid := Cal.grid mondayFirst month period.year
    for week in [:6] do putStr (grid.row week ++ "\n")
  return exitOk

/-- Standalone entry point for `cal`. -/
abbrev CalApplet := AppletTag "cal" runCal

end Lutils
