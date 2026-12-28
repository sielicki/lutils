-- SPDX-License-Identifier: Apache-2.0
/-
Usage: uptime [-p|--pretty|-s|--since|--raw]
Show the uptime and load averages, elapsed time, UTC boot time, or raw seconds.
-/
import Lutils.Shared.Calendar
import Lutils.Shared.Linux
import Lutils.Shared.LinuxLoad
import Lutils.Shared.TimeUnits

namespace Lutils

open Linux
open Lutils.TimeUnits

private def daysPerWeek := 7
private def daysPerYear := 365
private def yearsPerDecade := 10

/-- Pretty uptime counts fixed-length years, then weeks in the remaining days.
The result is independent of the boot date and any intervening leap years. -/
private def splitDays (days : Nat) : Nat × Nat × Nat × Nat :=
  let years := days / daysPerYear
  let remaining := days % daysPerYear
  (years / yearsPerDecade, years % yearsPerDecade, remaining / daysPerWeek, remaining % daysPerWeek)

private theorem splitDays_exact (days : Nat) :
    let (decades, years, weeks, rest) := splitDays days
    (decades * 10 + years) * 365 + weeks * 7 + rest = days := by
  dsimp [splitDays, daysPerWeek, daysPerYear, yearsPerDecade]
  omega

private def durationPart (count : Nat) (label : String) : String :=
  let noun := if count == 1 then label else label ++ "s"
  s!"{count} {noun}"

private def prettyUptime (seconds : Nat) : String :=
  let (days, hours, minutes) := elapsedParts seconds
  let (decades, years, weeks, rest) := splitDays days
  let larger := [(decades, "decade"), (years, "year"), (weeks, "week"), (rest, "day"),
                 (hours.val, "hour")]
  let parts := larger.filterMap fun (n, label) => if n == 0 then none else some (durationPart n label)
  -- Always print the final minutes field, including zero.
  "up " ++ ", ".intercalate (parts ++ [durationPart minutes.val "minute"])

#guard prettyUptime 59 == "up 0 minutes"
#guard prettyUptime 90060 == "up 1 day, 1 hour, 1 minute"
#guard prettyUptime 604800 == "up 1 week, 0 minutes"
#guard prettyUptime 31535999 == "up 52 weeks, 23 hours, 59 minutes"
#guard prettyUptime 31536000 == "up 1 year, 0 minutes"
#guard prettyUptime 315360000 == "up 1 decade, 0 minutes"

private def bootTimeUTC (stat : List String) : Except String String := do
  for line in stat do
    if let ["btime", value] := wordsOf line then
      let seconds ← parseNumber value
      let date := Std.Time.PlainDate.ofEpochDay (.ofInt (Int.ofNat (seconds / secondsPerDay)))
      let year := padLeft 4 '0' (toString date.year.toInt)
      let two := fun (n : Nat) => padLeft 2 '0' (toString n)
      let day := s!"{year}-{two date.month.val.toNat}-{two date.day.val.toNat}"
      return s!"{day} {(Calendar.clock (Int.ofNat seconds)).render}"
  throw "missing btime in /proc/stat"

#guard (bootTimeUTC ["cpu 1 2 3", "btime 86401"]).toOption == some "1970-01-02 00:00:01"
#guard (bootTimeUTC ["btime invalid", "btime 5"]).toOption.isNone
#guard (bootTimeUTC ["btime 1 2"]).toOption.isNone

private def uptimeUsage := "uptime [-p|--pretty|-s|--since|--raw]\n  -s, --since  show boot time in UTC"

def runUptime : Applet := linuxApplet uptimeUsage fun args => do
  match args with
  | [] => IO.println (← uptimeSummary)
  | ["--raw"] => IO.println (← uptimeSeconds)
  | ["-p"] | ["--pretty"] => IO.println (prettyUptime (← uptimeSeconds))
  | ["-s"] | ["--since"] =>
    let stat ← rows "/proc/stat"
    IO.println (← IO.ofExcept (bootTimeUTC stat))
  | _ => usageError
  return exitOk

abbrev UptimeApplet := AppletTag "uptime" runUptime

end Lutils
