-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Calendar
import Lutils.Shared.TextArgs

namespace Lutils.Hwclock

private def rtcIndex (path : String) : Except String Nat := do
  if path == "/dev/rtc" then return 0
  unless path.startsWith "/dev/rtc" do throw "invalid arguments (see --help)"
  TextApplet.parseNatural (path.drop 8).copy

def queryPath (args : List String) : Except String System.FilePath := do
  let opts ← TextApplet.parseArgs args ["-r", "--show", "-u", "--utc", "-ru", "-ur"]
    ["-f", "--rtc", "--sysroot"]
  unless opts.operands.isEmpty do throw "invalid arguments (see --help)"
  let i ← rtcIndex (opts.get "-f" (opts.get "--rtc" "/dev/rtc0"))
  let root := System.FilePath.mk (opts.get "--sysroot" "/")
  return root / "sys/class/rtc" / s!"rtc{i}" / "since_epoch"

structure Clock where
  days : Nat
  hour : Fin 24
  minute : Fin 60
  second : Fin 60

def splitTime (seconds : Nat) : Clock where
  days := seconds / 86400
  hour := ⟨seconds / 3600 % 24, Nat.mod_lt _ (by decide)⟩
  minute := ⟨seconds / 60 % 60, Nat.mod_lt _ (by decide)⟩
  second := ⟨seconds % 60, Nat.mod_lt _ (by decide)⟩

/-- No seconds are lost or counted twice at minute, hour or day boundaries. -/
theorem splitTime_exact (seconds : Nat) :
    let t := splitTime seconds
    t.days * 86400 + t.hour.val * 3600 + t.minute.val * 60 + t.second.val = seconds := by
  simp only [splitTime]
  omega

-- The first second of 10000-01-01 is outside the four-digit year format.
def checkedTime (seconds : Nat) : Except String Clock :=
  if seconds < 253402300800 then .ok (splitTime seconds)
  else .error "RTC time out of range"

theorem checkedTime_iff (seconds : Nat) :
    (checkedTime seconds).toOption.isSome = true ↔ seconds ≤ 253402300799 := by
  unfold checkedTime
  split <;> simp [Except.toOption] <;> omega

def report (input : String) : Except String String := do
  let seconds ← TextApplet.parseNatural input.trimAscii.copy
  let t ← checkedTime seconds
  let date := Std.Time.PlainDate.ofEpochDay (.ofInt (Int.ofNat t.days))
  let weekdays := ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
  let weekday := (weekdays[(t.days + 4) % 7]?).getD ""
  let month := ((Calendar.monthName date.month.val.toNat).take 3).copy
  let day := padLeft 2 ' ' (toString date.day.val)
  let fields := [t.hour.val, t.minute.val, t.second.val]
  let clock := ":".intercalate (fields.map fun n => padLeft 2 '0' (toString n))
  return s!"{weekday} {month} {day} {clock} {date.year.toInt}  0.000000 seconds"

#guard (rtcIndex "/dev/rtc").toOption == some 0
#guard (rtcIndex "/dev/rtc10").toOption == some 10
#guard (rtcIndex "/dev/rtc0/../rtc1").toOption.isNone
#guard (queryPath ["--systohc"]).toOption.isNone
#guard (report "951827696\n").toOption == some "Tue Feb 29 12:34:56 2000  0.000000 seconds"
#guard (report "253402300799").toOption == some "Fri Dec 31 23:59:59 9999  0.000000 seconds"
#guard (report "253402300800").toOption.isNone
#guard (report "-1").toOption.isNone

end Lutils.Hwclock
