-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Calendar
import Lutils.Shared.Cli
import Lutils.Shared.Linux
import Lutils.Shared.TimeUnits

namespace Lutils.Hwclock
open Lutils.TimeUnits

private def rtcIndex (path : String) : Except String Nat := do
  let device := "/dev/rtc"
  if path == device then return 0
  unless path.startsWith device do throw "invalid arguments (see --help)"
  Linux.parseNumber (path.drop device.length).copy

open scoped TextApplet in
def queryPath (args : List String) : Except String System.FilePath := do
  let opts ← cli% args ["-r", "--show", "-u", "--utc", "-ru", "-ur",
    "-f" : required, "--rtc" : required, "--sysroot" : required]
  unless opts.operands.isEmpty do throw "invalid arguments (see --help)"
  let i ← rtcIndex (opts.get "-f" (opts.get "--rtc" "/dev/rtc0"))
  let root := System.FilePath.mk (opts.get "--sysroot" "/")
  return root / "sys/class/rtc" / s!"rtc{i}" / "since_epoch"

/-- The first second of 10000-01-01 is outside the four-digit year format. -/
abbrev rtcLimit : Nat := 253402300800

def checkedTime (seconds : Nat) : Except String (Fin rtcLimit) :=
  if h : seconds < rtcLimit then .ok ⟨seconds, h⟩
  else .error "RTC time out of range"

theorem checkedTime_iff (seconds : Nat) :
    (checkedTime seconds).toOption.isSome = true ↔ seconds ≤ 253402300799 := by
  unfold checkedTime rtcLimit
  split <;> simp [Except.toOption] <;> omega

theorem checkedTime_preserves (seconds : Nat) (t : Fin rtcLimit)
    (h : checkedTime seconds = .ok t) : t.val = seconds := by
  unfold checkedTime at h
  split at h
  · cases h
    rfl
  · contradiction

private def timestamp (t : Fin rtcLimit) : String :=
  let days := t.val / secondsPerDay
  let date := Std.Time.PlainDate.ofEpochDay (.ofInt (Int.ofNat days))
  let weekdays := ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
  let epochThursday := 4
  let weekday := (weekdays[(days + epochThursday) % weekdays.length]?).getD ""
  let month := ((Calendar.monthName date.month.val.toNat).take 3).copy
  let day := padLeft 2 ' ' (toString date.day.val)
  let clock := (Calendar.clock (Int.ofNat t.val)).render
  s!"{weekday} {month} {day} {clock} {date.year.toInt}"

def report (input : String) : Except String String := do
  let seconds ← Linux.parseNumber input.trimAscii.copy
  let t ← checkedTime seconds
  return s!"{timestamp t}  0.000000 seconds"

#guard (rtcIndex "/dev/rtc").toOption == some 0
#guard (rtcIndex "/dev/rtc10").toOption == some 10
#guard (rtcIndex "/dev/rtc0/../rtc1").toOption.isNone
#guard (queryPath ["--systohc"]).toOption.isNone
#guard (report "0").toOption == some "Thu Jan  1 00:00:00 1970  0.000000 seconds"
#guard (report "951827696\n").toOption == some "Tue Feb 29 12:34:56 2000  0.000000 seconds"
#guard (report "253402300799").toOption == some "Fri Dec 31 23:59:59 9999  0.000000 seconds"
#guard (report "253402300800").toOption.isNone
#guard (report "-1").toOption.isNone
#guard match report "bad\n" with
  | .error message => message == "invalid number: bad"
  | .ok _ => false

end Lutils.Hwclock
