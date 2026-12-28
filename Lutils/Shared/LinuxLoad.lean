-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Calendar
import Lutils.Shared.Linux
import Lutils.Shared.TimeUnits

namespace Lutils.Linux

private def loadWindowCount := 3

/-- Keep the kernel's spelling of the one-, five- and fifteen-minute averages. -/
def parseLoads (text : String) : List String :=
  (wordsOf text).take loadWindowCount

/-- Only the whole seconds before the first decimal point in /proc/uptime matter. -/
def parseUptimeSeconds (text : String) : Except String Nat :=
  parseNumber ((text.splitOn ".").headD "")

def elapsedParts (seconds : Nat) : Nat × Fin TimeUnits.hoursPerDay × Fin TimeUnits.minutesPerHour :=
  let t := Calendar.clock seconds
  (seconds / TimeUnits.secondsPerDay, t.hour, t.minute)

/-- The displayed units account for every complete minute of uptime. -/
theorem elapsedParts_exact (seconds : Nat) :
    let (days, hours, minutes) := elapsedParts seconds
    days * 1440 + hours.val * 60 + minutes.val = seconds / 60 := by
  dsimp [elapsedParts, TimeUnits.secondsPerDay]
  have h := Calendar.clock_exact seconds
  have hs := (Calendar.clock seconds).second.isLt
  omega

def elapsedText (seconds : Nat) : String :=
  let (days, hours, minutes) := elapsedParts seconds
  s!"up {days}d {hours.val}h {minutes.val}m"

def uptimeSummaryText (seconds : Nat) (averages : List String) : String :=
  elapsedText seconds ++ ", load average: " ++ ", ".intercalate averages

#guard (parseUptimeSeconds "86399.99 123456.78").toOption == some 86399
#guard match parseUptimeSeconds "bad.25 1.00" with
  | .error msg => msg == "invalid number: bad"
  | .ok _ => false
#guard elapsedText 86399 == "up 0d 23h 59m"
#guard uptimeSummaryText 86400 (parseLoads "0.10  0.20\t0.30 1/42 99") ==
  "up 1d 0h 0m, load average: 0.10, 0.20, 0.30"

def loads : IO (List String) := do
  return parseLoads (← textAt "/proc/loadavg")

def uptimeSeconds : IO Nat := do
  IO.ofExcept (parseUptimeSeconds (← textAt "/proc/uptime"))

def uptimeSummary : IO String := do
  return uptimeSummaryText (← uptimeSeconds) (← loads)

end Lutils.Linux
