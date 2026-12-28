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
private abbrev leapInterval := 4
private abbrev centuryYears := 100
private abbrev cycleYears := 400
private abbrev yearDigits := 4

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
  if year == 0 || year ≥ 10 ^ yearDigits || month.any (fun m => m == 0 || m > monthsPerYear) then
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

private def isLeapYear (year : Nat) : Bool :=
  year % leapInterval == 0 && (year % centuryYears != 0 || year % cycleYears == 0)

private def monthSizes (year : Nat) : List Nat :=
  [31, if isLeapYear year then 29 else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]

/-- Count the leap days in completed years. Omit century years and restore
those that end a full Gregorian cycle. -/
private def leapDaysThrough (years : Nat) : Nat :=
  years / leapInterval - years / centuryYears + years / cycleYears

private theorem leapDays_cycle (years : Nat) :
    leapDaysThrough (years + 400) = leapDaysThrough years + 97 := by
  unfold leapDaysThrough leapInterval centuryYears cycleYears
  omega

/-- January 1 of year 1 was Monday. Each common year shifts the weekday by
one day (52 full weeks plus one day), and each leap day adds another. -/
private def januaryWeekday (mondayFirst : Bool) (year : Nat) : Nat :=
  let epoch := if mondayFirst then 0 else 1
  let completed := year - 1
  (epoch + completed + leapDaysThrough completed) % daysPerWeek

private def daysBeforeMonth (sizes : List Nat) (month : Nat) : Nat :=
  (sizes.take (month - 1)).sum

structure Grid where
  weekday : Nat
  days : Nat
  deriving BEq

def grid (mondayFirst : Bool) (month year : Nat) : Grid :=
  let sizes := monthSizes year
  let weekday := (januaryWeekday mondayFirst year + daysBeforeMonth sizes month) % daysPerWeek
  ⟨weekday, (sizes[month - 1]?).getD 0⟩

/-- A Gregorian cycle preserves both the start weekday and the month length. -/
theorem grid_cycle (mondayFirst : Bool) (month year : Nat) (h : 0 < year) :
    grid mondayFirst month (year + 400) = grid mondayFirst month year := by
  have sizes : monthSizes (year + 400) = monthSizes year := by
    unfold monthSizes isLeapYear leapInterval centuryYears cycleYears
    rw [show (year + 400) % 4 = year % 4 by omega,
        show (year + 400) % 100 = year % 100 by omega,
        show (year + 400) % 400 = year % 400 by omega]
  have jan : januaryWeekday mondayFirst (year + 400) = januaryWeekday mondayFirst year := by
    dsimp only [januaryWeekday, daysPerWeek]
    rw [show year + 400 - 1 = year - 1 + 400 by omega, leapDays_cycle]
    omega
  simp only [grid, sizes, jan]

def Grid.day? (g : Grid) (slot : Nat) : Option Nat :=
  if g.weekday ≤ slot ∧ slot < g.weekday + g.days then some (slot - g.weekday + 1)
  else none

/-- Every day has exactly one slot, with blanks before and after the month. -/
theorem Grid.day_eq_some_iff (g : Grid) (slot day : Nat) :
    g.day? slot = some day ↔ 1 ≤ day ∧ day ≤ g.days ∧ slot + 1 = g.weekday + day := by
  unfold Grid.day?
  split <;> simp <;> omega

/-- ISO week 1 contains January 4. Convert the one-based day to a slot
relative to January 1, then find its Monday-first row. -/
private def firstIsoRow (januarySlot : Nat) : Nat :=
  let anchorDay := 4
  (januarySlot + (anchorDay - 1)) / daysPerWeek

private theorem firstIsoRow_zero_iff (weekday : Nat) :
    firstIsoRow weekday = 0 ↔ weekday ≤ 3 := by
  dsimp only [firstIsoRow, daysPerWeek]
  omega

/-- An opening row carried over from last year belongs to week 53 if
January 1 is Friday, or Saturday immediately after a leap year. -/
private def previousIsoWeek (year jan : Nat) : Nat :=
  let friday := 4  -- Monday is column zero.
  let saturday := friday + 1
  if jan == friday || (jan == saturday && isLeapYear (year - 1)) then 53 else 52

/-- Count rows from the week containing January 1. Keep both ISO year
boundaries in the same grid so December can display week 1. -/
private def isoWeek (year row : Nat) : Nat :=
  let jan := januaryWeekday true year
  let first := firstIsoRow jan
  let next := firstIsoRow (jan + (monthSizes year).sum)
  if row < first then previousIsoWeek year jan
  else if row ≥ next then 1
  else row + 1 - first

theorem january_fourth (year : Nat) :
    isoWeek year (((grid true 1 year).weekday + 3) / 7) = 1 := by
  have jan : (grid true 1 year).weekday = januaryWeekday true year := by
    simp [grid, daysBeforeMonth, januaryWeekday]
  rw [jan]
  dsimp only [isoWeek, firstIsoRow, daysPerWeek]
  split
  · omega
  · split <;> omega

def Grid.row (g : Grid) (week : Nat) (offset : Nat := 0) (digits : Nat := 2) : String :=
  let cells := (List.range daysPerWeek).map fun column =>
    let day := g.day? (week * daysPerWeek + column)
    padLeft digits ' ' ((day.map fun d => toString (offset + d)).getD "")
  " ".intercalate cells

/-- Give an odd spare column to the left margin. -/
private def centerPadding (gap : Nat) : Nat × Nat :=
  let right := gap / 2
  (gap - right, right)

private theorem centerPadding_spec (gap : Nat) :
    let (left, right) := centerPadding gap
    left + right = gap ∧ right ≤ left ∧ left ≤ right + 1 := by
  dsimp only [centerPadding]
  omega

private def centered (width : Nat) (title : String) : String :=
  let (left, right) := centerPadding (width - title.length)
  TextApplet.spaces left ++ title ++ TextApplet.spaces right

private def Layout.digits (layout : Layout) : Nat := if layout.ordinal then 3 else 2

private def weekDigits := 2

private def Layout.weekPrefix (layout : Layout) : String :=
  if layout.weeks then TextApplet.spaces (weekDigits + 1) else ""

private def Layout.width (layout : Layout) : Nat :=
  let gaps := daysPerWeek - 1
  daysPerWeek * layout.digits + gaps + layout.weekPrefix.length

private def Layout.gutter (layout : Layout) : String := if layout.yearly then "   " else "  "

private def monthsPerRow := 3

private def Layout.rowWidth (layout : Layout) : Nat :=
  monthsPerRow * layout.width + (monthsPerRow - 1) * layout.gutter.length

#guard Layout.width {} == 20 && Layout.width { weeks := true } == 23
#guard Layout.width { ordinal := true } == 27 && Layout.width { ordinal := true, weeks := true } == 30
#guard Layout.rowWidth { yearly := true } == 66
#guard centered 6 "Jan" == "  Jan " && centered 2 "Jan" == "Jan"

-- A 31-day month can start after six leading blanks, reaching a sixth row.
private def monthRows := 6

/-- Count months from January of year zero so adjacent months stay
consecutive across year boundaries. Only the displayed month is one-based. -/
private def monthIndex (year month : Nat) : Nat :=
  year * monthsPerYear + (month - 1)

private def yearMonth (index : Nat) : Nat × Nat :=
  (index / monthsPerYear, index % monthsPerYear + 1)

private theorem yearMonth_index (year month : Nat) (h : 1 ≤ month ∧ month ≤ 12) :
    yearMonth (monthIndex year month) = (year, month) := by
  simp only [yearMonth, monthIndex, monthsPerYear, Prod.mk.injEq]
  omega

private def monthLines (layout : Layout) (index : Nat) : List String :=
  let (year, month) := yearMonth index
  let title := Calendar.monthName month ++
    if layout.yearly then "" else " " ++ padLeft yearDigits '0' (toString year)
  let days := if layout.mondayFirst then ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    else ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
  let digits := layout.digits
  let header := layout.weekPrefix ++ " ".intercalate (days.map fun d => (d.take digits).copy)
  let g := grid layout.mondayFirst month year
  let before := daysBeforeMonth (monthSizes year) month
  let firstRow := (before + januaryWeekday layout.mondayFirst year) / daysPerWeek
  let weeks := (List.range monthRows).map fun week =>
    let cells := g.row week (if layout.ordinal then before else 0) digits
    if !layout.weeks then cells
    else if week * daysPerWeek ≥ g.weekday + g.days then layout.weekPrefix ++ cells
    else
      let row := firstRow + week
      let number := if layout.mondayFirst then isoWeek year row else row + 1
      padLeft weekDigits ' ' (toString number) ++ " " ++ cells
  centered layout.width title :: header :: weeks

private def threeMonths (layout : Layout) (start : Nat) : String :=
  let join := List.zipWith (fun (a b : String) => a ++ layout.gutter ++ b)
  let lines := join (monthLines layout start)
    (join (monthLines layout (start + 1)) (monthLines layout (start + 2)))
  "\n".intercalate lines ++ "\n"

def render (layout : Layout) (period : Period) : String :=
  let jan := monthIndex period.year 1
  let selected := monthIndex period.year (period.month.getD 1)
  if layout.yearly then
    let heading := centered layout.rowWidth (padLeft yearDigits '0' (toString period.year))
    let rows := if layout.three then threeMonths layout (jan - 1) else
      String.join ((List.range (monthsPerYear / monthsPerRow)).map fun q =>
        threeMonths layout (jan + monthsPerRow * q))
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
#guard (options ["9999"]).toOption.isSome && (options ["10000"]).toOption.isNone
#guard yearMonth (monthIndex 2024 1 - 1) == (2023, 12)
#guard options ["13", "2000"] = .error "invalid month or year"
#guard options ["13", "bad"] = .error "invalid number: 'bad'"
#guard options ["--", "-m"] = .error "invalid number: '-m'"
#guard options ["1", "2", "3"] = .error "expected month and year"
#guard current (-1) = .ok ⟨1969, some 12⟩
#guard grid false 2 1900 == ⟨4, 28⟩
#guard (grid true 2 2000).row 4 == "28 29" ++ TextApplet.spaces 15
#guard (grid false 1 2000).row 5 == "30 31" ++ TextApplet.spaces 15
#guard isoWeek 2005 0 == 53 && isoWeek 2022 0 == 52
#guard isoWeek 2020 52 == 53 && isoWeek 2026 0 == 1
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
