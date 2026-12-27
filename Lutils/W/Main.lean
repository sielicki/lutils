-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.LinuxLoad
import Lutils.Shared.LinuxProcess

namespace Lutils

open Linux

-- A process controls its own name. Keep C0, DEL and C1 controls out of terminal output.
private def displayProcessName (name : String) : String :=
  String.ofList (name.toList.map fun c =>
    if c.toNat < 32 || (127 ≤ c.toNat && c.toNat ≤ 159) then '?' else c)

private def wUsage := "w [-h|--no-header] [--]"

private def wOptionError (message : String) : IO Unit :=
  throw (IO.userError s!"{message}\n\nUsage: {wUsage}")

/-- List foreground terminal processes, optionally omitting both header lines. -/
def runW : Applet := linuxApplet wUsage fun args => do
  let (options, operands) := splitDoubleDash args
  let mut header := true
  for arg in options do
    if let some code ← handleMetaFlags "w" wUsage [arg] then return code
    if arg == "--no-header" then
      header := false
    else if arg.startsWith "--no-header=" then
      wOptionError "option '--no-header' doesn't allow an argument"
    else if arg.startsWith "--" then
      wOptionError s!"unrecognized option '{arg}'"
    else if arg.startsWith "-" && arg != "-" then
      for flag in arg.toList.drop 1 do
        if flag != 'h' then wOptionError s!"invalid option -- '{flag}'"
        header := false
    else
      wOptionError s!"unexpected operand '{arg}'"
  if let arg :: _ := operands then wOptionError s!"unexpected operand '{arg}'"
  if header then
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
