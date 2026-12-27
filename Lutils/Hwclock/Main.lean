-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Calendar
import Lutils.Shared.Linux

namespace Lutils

open Linux

private def rtcName (path : String) : IO String := do
  if path == "/dev/rtc" then return "rtc0"
  unless path.startsWith "/dev/rtc" do usageError
  let i ← number (path.drop 8).copy
  return s!"rtc{i}"

private def rtcTimestamp (seconds : Nat) : String :=
  let days := seconds / 86400
  let date := Std.Time.PlainDate.ofEpochDay (.ofInt (Int.ofNat days))
  let weekdays := ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
  let weekday := (weekdays[(days + 4) % 7]?).getD ""
  let month := ((Calendar.monthName date.month.val.toNat).take 3).copy
  let day := padLeft 2 ' ' (toString date.day.val)
  let fields := [seconds / 3600 % 24, seconds / 60 % 60, seconds % 60]
  let clock := ":".intercalate (fields.map fun n => padLeft 2 '0' (toString n))
  s!"{weekday} {month} {day} {clock} {date.year.toInt}"

def runHwclock : Applet :=
  TextApplet.run "hwclock [-r] [-u] [-f /dev/rtcN] [--sysroot DIR] (UTC)" fun args => do
    let opts ← TextApplet.parse args ["-r", "--show", "-u", "--utc", "-ru", "-ur"]
      ["-f", "--rtc", "--sysroot"]
    unless opts.operands.isEmpty do usageError
    let name ← rtcName (opts.get "-f" (opts.get "--rtc" "/dev/rtc0"))
    let root := System.FilePath.mk (opts.get "--sysroot" "/")
    let seconds ← number (← textAt (root / "sys/class/rtc" / name / "since_epoch").toString)
    if seconds > 253402300799 then throw (IO.userError "RTC time out of range")
    IO.println s!"{rtcTimestamp seconds}  0.000000 seconds"
    return exitOk

abbrev HwclockApplet := AppletTag "hwclock" runHwclock

end Lutils
