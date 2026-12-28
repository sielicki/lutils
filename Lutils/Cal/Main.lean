-- SPDX-License-Identifier: Apache-2.0
/- Gregorian calendars with Sunday or Monday week starts. -/
import Lutils.Shared.Calendar
import Lutils.Shared.Cli
import Lutils.Shared.TimeUnits

namespace Lutils
namespace Cal
open Lutils.TimeUnits

private abbrev daysPerWeek := 7
private abbrev monthsPerYear := 12

structure Period where
  year : Nat
  month : Option Nat := none
  deriving DecidableEq

structure Layout where
  mondayFirst : Bool := false
  ordinal : Bool := false
  weeks : Bool := false
  three : Bool := false
  yearly : Bool := false
  deriving DecidableEq

private def checkedPeriod (year : Nat) (month : Option Nat := none) : Except String Period := do
  if year == 0 || year > 9999 || month.any (fun m => m == 0 || m > monthsPerYear) then
    throw "invalid month or year"
  return ⟨year, month⟩

open scoped TextApplet in
/-- Leave the period unspecified until the caller reads the clock.
`--iso` selects the proleptic Gregorian calendar already used by this applet.
The separate `-m` option switches the first weekday and week numbering. -/
def options (args : List String) : Except String (Layout × Option Period) := do
  let opts ← cli% args ["-m", "--monday", "-j", "--julian", "-w", "--week",
                         "-3", "--three", "-y", "--year", "--iso"]
  let period ← match opts.operands with
    | [] => pure none
    | [y] => do some <$> checkedPeriod (← TextApplet.parseNatural y)
    | [m, y] => do
      let month ← TextApplet.parseNatural m
      some <$> checkedPeriod (← TextApplet.parseNatural y) (some month)
    | _ => throw "expected month and year"
  return ({ mondayFirst := opts.has "-m" || opts.has "--monday"
            ordinal := opts.has "-j" || opts.has "--julian"
            weeks := opts.has "-w" || opts.has "--week"
            three := opts.has "-3" || opts.has "--three"
            yearly := opts.has "-y" || opts.has "--year" }, period)

def current (seconds : Int) : Except String Period :=
  let date := Std.Time.PlainDate.ofEpochDay (.ofInt (seconds / secondsPerDay))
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
  let jan := offset + past + past / 4 - past / 100 + past / 400
  let weekday := (jan + (sizes.take (month - 1)).sum) % daysPerWeek
  ⟨weekday, (sizes[month - 1]?).getD 0⟩

/-- A Gregorian cycle preserves both the start weekday and the month length. -/
theorem grid_cycle (mondayFirst : Bool) (month year : Nat) (h : 0 < year) :
    grid mondayFirst month (year + 400) = grid mondayFirst month year := by
  have sizes : monthSizes (year + 400) = monthSizes year := by
    unfold monthSizes
    rw [show (year + 400) % 4 = year % 4 by omega,
        show (year + 400) % 100 = year % 100 by omega,
        show (year + 400) % 400 = year % 400 by omega]
  simp only [grid, sizes, daysPerWeek]
  congr 1
  omega

def Grid.day? (g : Grid) (slot : Nat) : Option Nat :=
  if g.weekday ≤ slot ∧ slot < g.weekday + g.days then some (slot - g.weekday + 1)
  else none

/-- Every day has exactly one slot, with blanks before and after the month. -/
theorem Grid.day_eq_some_iff (g : Grid) (slot day : Nat) :
    g.day? slot = some day ↔ 1 ≤ day ∧ day ≤ g.days ∧ slot + 1 = g.weekday + day := by
  unfold Grid.day?
  split <;> simp <;> omega

/-- Count rows from the week containing January 1. ISO week 1 contains
January 4, so the first and last rows can belong to a different ISO year. -/
private def isoWeek (year row : Nat) : Nat :=
  let jan := (grid true 1 year).weekday
  let first := (jan + 3) / daysPerWeek
  let next := (jan + (monthSizes year).sum + 3) / daysPerWeek
  if row < first then
    -- The preceding year had 53 weeks if January 1 falls on Friday,
    -- or on Saturday following a leap year.
    if jan == 4 || (jan == 5 && (monthSizes (year - 1)).sum == 366)
    then 53 else 52
  else if row ≥ next then 1
  else row + 1 - first

theorem january_fourth (year : Nat) :
    isoWeek year (((grid true 1 year).weekday + 3) / 7) = 1 := by
  dsimp only [isoWeek, daysPerWeek]
  split
  · omega
  · split <;> omega

def Grid.row (g : Grid) (week : Nat) (offset : Nat := 0) (digits : Nat := 2) : String :=
  let cells := (List.range daysPerWeek).map fun column =>
    let day := g.day? (week * daysPerWeek + column)
    padLeft digits ' ' ((day.map fun d => toString (offset + d)).getD "")
  " ".intercalate cells

private def centered (width : Nat) (title : String) : String :=
  let gap := width - title.length
  TextApplet.spaces ((gap + 1) / 2) ++ title ++ TextApplet.spaces (gap / 2)

private def Layout.digits (layout : Layout) : Nat := if layout.ordinal then 3 else 2

private def Layout.width (layout : Layout) : Nat :=
  let gaps := daysPerWeek - 1
  daysPerWeek * layout.digits + gaps + (if layout.weeks then 3 else 0)

#guard Layout.width {} == 20 && Layout.width { weeks := true } == 23
#guard Layout.width { ordinal := true } == 27 && Layout.width { ordinal := true, weeks := true } == 30

/-- A month index counts from January of year zero. Adjacent months then
stay consecutive even when a three-month view crosses a year boundary. -/
private def monthLines (layout : Layout) (index : Nat) : List String :=
  let year := index / monthsPerYear
  let month := index % monthsPerYear + 1
  let title := Calendar.monthName month ++
    if layout.yearly then "" else " " ++ padLeft 4 '0' (toString year)
  let days := if layout.mondayFirst then ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    else ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
  let digits := layout.digits
  let header := (if layout.weeks then "   " else "") ++
    " ".intercalate (days.map fun d => (d.take digits).copy)
  let g := grid layout.mondayFirst month year
  let before := ((monthSizes year).take (month - 1)).sum
  let firstRow := (before + (grid layout.mondayFirst 1 year).weekday) / daysPerWeek
  let weeks := (List.range 6).map fun week =>
    let cells := g.row week (if layout.ordinal then before else 0) digits
    if !layout.weeks then cells
    else if week * daysPerWeek ≥ g.weekday + g.days then "   " ++ cells
    else
      let row := firstRow + week
      let number := if layout.mondayFirst then isoWeek year row else row + 1
      padLeft 2 ' ' (toString number) ++ " " ++ cells
  centered layout.width title :: header :: weeks

private def threeMonths (layout : Layout) (start : Nat) : String :=
  let gap := if layout.yearly then "   " else "  "
  let join := List.zipWith (fun (a b : String) => a ++ gap ++ b)
  let lines := join (monthLines layout start)
    (join (monthLines layout (start + 1)) (monthLines layout (start + 2)))
  "\n".intercalate lines ++ "\n"

def render (layout : Layout) (period : Period) : String :=
  let jan := period.year * monthsPerYear
  let selected := jan + (period.month.getD 1 - 1)
  if layout.yearly then
    let heading := centered (3 * layout.width + 6) (padLeft 4 '0' (toString period.year))
    let rows := if layout.three then threeMonths layout (jan - 1) else
      String.join ((List.range 4).map fun q => threeMonths layout (jan + 3 * q))
    heading ++ "\n\n" ++ rows
  else if layout.three then threeMonths layout (selected - 1)
  else
    -- Preserve the stacked month format for a bare year.
    let months := if period.month.isSome then [selected] else List.range' jan monthsPerYear
    String.join (months.map fun m => "\n".intercalate (monthLines layout m) ++ "\n")

#guard options ["-m"] = .ok ({ mondayFirst := true }, none)
#guard options ["--monday", "2", "2000"] = .ok ({ mondayFirst := true }, some ⟨2000, some 2⟩)
#guard options ["2024"] = .ok ({}, some ⟨2024, none⟩)
#guard options ["0"] = .error "invalid month or year"
#guard options ["13", "2000"] = .error "invalid month or year"
#guard options ["13", "bad"] = .error "invalid number: 'bad'"
#guard options ["--", "-m"] = .error "invalid number: '-m'"
#guard options ["1", "2", "3"] = .error "expected month and year"
#guard current (-1) = .ok ⟨1969, some 12⟩
#guard grid false 2 1900 == ⟨4, 28⟩
#guard (grid true 2 2000).row 4 == "28 29" ++ TextApplet.spaces 15
#guard (grid false 1 2000).row 5 == "30 31" ++ TextApplet.spaces 15
#guard isoWeek 2021 0 == 53 && isoWeek 2021 1 == 1
#guard isoWeek 2024 52 == 1
#guard (grid false 2 2024).row 4 31 3 == " 56  57  58  59  60" ++ TextApplet.spaces 8

end Cal

def runCal : Applet := TextApplet.run "cal [-m] [-j] [-w] [-3] [-y] [--iso] [[MONTH] YEAR]" fun args => do
  let (layout, requested) ← IO.ofExcept (Cal.options args)
  let period ← match requested with
    | none => do IO.ofExcept (Cal.current (← Calendar.now))
    | some period => do
      if layout.three && !layout.yearly && period.month.isNone then
        let today ← IO.ofExcept (Cal.current (← Calendar.now))
        pure { period with month := today.month }
      else pure period
  putStr (Cal.render layout period)
  return exitOk

/-- Standalone entry point for `cal`. -/
abbrev CalApplet := AppletTag "cal" runCal

end Lutils
