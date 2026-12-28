-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ascii
import Lutils.Shared.Linux
import Lutils.Shared.LinuxLoad
import Lutils.Shared.LinuxProcess

namespace Lutils

open Linux

private def c1ControlLimit := 0xa0

/-- A process controls its own name. Keep C0, DEL and C1 controls out of terminal output. -/
private def displayProcessName (name : String) : String :=
  name.map fun c =>
    if c < ' ' || (Ascii.Control.del.char ≤ c && c.toNat < c1ControlLimit) then '?' else c

/-- A terminal belongs in the report only when its foreground group matches
the process group. The process name may itself contain a closing parenthesis. -/
private def foregroundLine (row : ProcessRow) (stat : String) : Option String := do
  let fields := wordsOf ((stat.splitOn ") ").getLast?.getD "")
  let _ :: _ :: group :: session :: tty :: foreground :: _ := fields | none
  guard (tty != "0" && group == foreground)
  return s!"{row.uid} {tty} {session} {row.pid} {displayProcessName row.name}"

#guard displayProcessName "\x1f ~\x7f\x80\x9f\xa0λ" == "? ~???\xa0λ"
#guard
  let row : ProcessRow := ⟨42, "job\n", "S", "1", "1000", 0⟩
  foregroundLine row "42 (a) b) S 1 5 7 12 5" == some "1000 12 7 42 job?" &&
    (foregroundLine row "42 (job) S 1 5 7 0 5").isNone &&
    (foregroundLine row "42 (job) S 1 5 7 12 6").isNone &&
    (foregroundLine row "42 (job) S 1").isNone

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
    if let some line := foregroundLine row stat then IO.println line
  return exitOk

abbrev WApplet := AppletTag "w" runW

end Lutils
