-- SPDX-License-Identifier: Apache-2.0
/-
Usage: uptime [-p|--pretty|-s|--since|--raw]
Show the uptime and load averages, elapsed time, UTC boot time, or raw seconds.
-/
import Lutils.Shared.Calendar
import Lutils.Shared.Linux
import Lutils.Shared.LinuxLoad

namespace Lutils

open Linux

private def prettyUptime (seconds : Nat) : String := Id.run do
  let day := 24 * 60
  let units := [(3650 * day, "decade"), (365 * day, "year"), (7 * day, "week"),
                (day, "day"), (60, "hour"), (1, "minute")]
  let mut minutes := seconds / 60
  let mut parts : Array String := #[]
  for (size, label) in units do
    let count := minutes / size
    minutes := minutes % size
    if count != 0 || size == 1 then
      let noun := if count == 1 then label else label ++ "s"
      parts := parts.push s!"{count} {noun}"
  return "up " ++ ", ".intercalate parts.toList

private def bootTimeUTC : IO String := do
  for line in ← rows "/proc/stat" do
    if let ["btime", value] := wordsOf line then
      let seconds ← number value
      let date := Std.Time.PlainDate.ofEpochDay (.ofInt (Int.ofNat (seconds / 86400)))
      let year := padLeft 4 '0' (toString date.year.toInt)
      let two := fun (n : Nat) => padLeft 2 '0' (toString n)
      let day := s!"{year}-{two date.month.val.toNat}-{two date.day.val.toNat}"
      return s!"{day} {two (seconds / 3600 % 24)}:{two (seconds / 60 % 60)}:{two (seconds % 60)}"
  throw (IO.userError "missing btime in /proc/stat")

private def uptimeUsage := "uptime [-p|--pretty|-s|--since|--raw]\n  -s, --since  show boot time in UTC"

def runUptime : Applet := linuxApplet uptimeUsage fun args => do
  match args with
  | [] => IO.println (← uptimeSummary)
  | ["--raw"] => IO.println (← uptimeSeconds)
  | ["-p"] | ["--pretty"] => IO.println (prettyUptime (← uptimeSeconds))
  | ["-s"] | ["--since"] => IO.println (← bootTimeUTC)
  | _ => usageError
  return exitOk

abbrev UptimeApplet := AppletTag "uptime" runUptime

end Lutils
