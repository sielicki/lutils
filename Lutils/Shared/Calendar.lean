-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet
import Lutils.Shared.TimeUnits
import Std.Time.DateTime.Timestamp
import Std.Time.Date.PlainDate

namespace Lutils.Calendar
open Lutils.TimeUnits

def now : IO Int := do
  return (← Std.Time.Timestamp.now).toSecondsSinceUnixEpoch.toInt

def monthName (month : Nat) : String :=
  (["January", "February", "March", "April", "May", "June",
    "July", "August", "September", "October", "November", "December"][month - 1]?).getD ""

abbrev daysPerWeek : Nat := 7

open Std.Time (Weekday)

def weekdayName : Weekday → String
  | .monday => "Mon"
  | .tuesday => "Tue"
  | .wednesday => "Wed"
  | .thursday => "Thu"
  | .friday => "Fri"
  | .saturday => "Sat"
  | .sunday => "Sun"

private def advanceWeekday (first : Weekday) : Nat → Weekday
  | 0 => first
  | n + 1 => advanceWeekday first.next n

/-- Unix day zero was Thursday. Take the Euclidean remainder before converting
to a natural number so negative dates wrap into the previous week. -/
def weekdayOfEpochDay (day : Int) : Weekday :=
  advanceWeekday .thursday (day % daysPerWeek).toNat

theorem weekdayOfEpochDay_periodic (day : Int) :
    weekdayOfEpochDay (day + 7) = weekdayOfEpochDay day := by
  unfold weekdayOfEpochDay daysPerWeek
  apply congrArg (advanceWeekday .thursday)
  omega

def weekNames (first : Weekday) : List String :=
  (List.range daysPerWeek).map fun i => weekdayName (advanceWeekday first i)

#guard weekNames .sunday == ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
#guard weekNames .monday == ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
#guard ([-8, -7, -1, 0, 1, 7] : List Int).map (weekdayName ∘ weekdayOfEpochDay) ==
  ["Wed", "Thu", "Wed", "Thu", "Fri", "Thu"]

structure Clock where
  hour : Fin 24
  minute : Fin 60
  second : Fin 60

/-- Take the remainder before converting to a natural number so negative
readings wrap to the previous cycle. -/
private def clockField (period : Nat) [NeZero period] (total : Int) : Fin period :=
  let positive := Nat.pos_of_neZero period
  ⟨(total % period).toNat,
    (Int.toNat_lt' positive).mpr (Int.emod_lt_of_pos total (Int.natCast_pos.mpr positive))⟩

/-- Euclidean division keeps pre-epoch time within the same UTC day. -/
def clock (seconds : Int) : Clock :=
  ⟨clockField hoursPerDay (seconds / secondsPerHour),
   clockField minutesPerHour (seconds / secondsPerMinute),
   clockField secondsPerMinute seconds⟩

theorem clock_exact (seconds : Int) :
    let t := clock seconds
    seconds / 86400 * 86400 + t.hour.val * 3600 + t.minute.val * 60 + t.second.val = seconds := by
  dsimp [clock, clockField, secondsPerHour, hoursPerDay, secondsPerMinute, minutesPerHour]
  omega

/-- Clocks agree exactly when the timestamps differ by whole days.
This also covers negative timestamps on opposite sides of the epoch. -/
theorem clock_eq_iff (a b : Int) : clock a = clock b ↔ (a - b) % 86400 = 0 := by
  constructor
  · intro h
    have ha := clock_exact a
    have hb := clock_exact b
    rw [h] at ha
    omega
  · intro h
    simp only [clock, clockField, Clock.mk.injEq, Fin.mk.injEq, secondsPerHour, hoursPerDay,
      secondsPerMinute, minutesPerHour]
    omega

def Clock.render (t : Clock) : String :=
  let two := fun n : Nat => padLeft 2 '0' (toString n)
  two t.hour.val ++ ":" ++ two t.minute.val ++ ":" ++ two t.second.val

#guard (clock (-86401)).render == "23:59:59"
#guard (clock (-3601)).render == "22:59:59"
#guard (clock 90061).render == "01:01:01"

/-- UTC asctime layout, with a space-padded day of month and no trailing newline. -/
def asctimeUTC (seconds : Int) : String :=
  let days := seconds / secondsPerDay
  let date := Std.Time.PlainDate.ofEpochDay (.ofInt days)
  let weekday := weekdayName (weekdayOfEpochDay days)
  let month := ((monthName date.month.val.toNat).take 3).copy
  let day := padLeft 2 ' ' (toString date.day.val)
  s!"{weekday} {month} {day} {(clock seconds).render} {date.year.toInt}"

#guard asctimeUTC (-1) == "Wed Dec 31 23:59:59 1969"
#guard asctimeUTC 0 == "Thu Jan  1 00:00:00 1970"

/-- UTC file timestamps used by stat and unified diff headers. -/
def fileTime (time : IO.FS.SystemTime) : String :=
  let day := Std.Time.PlainDate.ofEpochDay (.ofInt (time.sec / secondsPerDay))
  let date := padLeft 4 '0' (toString day.year.toInt) ++ "-" ++
    padLeft 2 '0' (toString day.month.val) ++ "-" ++ padLeft 2 '0' (toString day.day.val)
  date ++ " " ++ (clock time.sec).render ++ "." ++ padLeft 9 '0' (toString time.nsec) ++ " +0000"

#guard fileTime ⟨-1, 42⟩ == "1969-12-31 23:59:59.000000042 +0000"
#guard fileTime ⟨86400, 0⟩ == "1970-01-02 00:00:00.000000000 +0000"

end Lutils.Calendar
