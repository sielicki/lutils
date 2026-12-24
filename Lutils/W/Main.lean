import Lutils.Shared.Linux
import Lutils.Shared.LinuxLoad
import Lutils.Shared.LinuxProcess

namespace Lutils

open Linux

-- A process controls its own name. Keep C0, DEL and C1 controls out of terminal output.
private def displayProcessName (name : String) : String :=
  String.ofList (name.toList.map fun c =>
    if c.toNat < 32 || (127 ≤ c.toNat && c.toNat ≤ 159) then '?' else c)

/-- `w [-h|--no-header]` lists foreground terminal processes, optionally omitting both header lines. -/
def runW : Applet := linuxApplet "w [-h|--no-header]" fun args => do
  unless [[], ["-h"], ["--no-header"]].contains args do usageError
  if args.isEmpty then
    IO.println (← uptimeSummary)
    IO.println "UID TTY_NR SESSION PID WHAT"
  for row in ← processes do
    let .ok stat ← (textAt s!"/proc/{row.pid}/stat").toBaseIO | continue
    let fields := wordsOf ((stat.splitOn ") ").getLast?.getD "")
    let _ :: _ :: group :: session :: tty :: foreground :: _ := fields | continue
    if tty != "0" && group == foreground then
      IO.println s!"{row.uid} {tty} {session} {row.pid} {displayProcessName row.name}"
  return exitOk

abbrev WApplet := AppletTag "w" runW

end Lutils
