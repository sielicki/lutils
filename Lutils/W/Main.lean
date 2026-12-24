import Lutils.Shared.Linux
import Lutils.Shared.LinuxLoad
import Lutils.Shared.LinuxProcess

namespace Lutils

open Linux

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
      IO.println s!"{row.uid} {tty} {session} {row.pid} {row.name}"
  return exitOk

abbrev WApplet := AppletTag "w" runW

end Lutils
