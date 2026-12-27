-- SPDX-License-Identifier: Apache-2.0
/- Usage: snice [+PRIORITY] [-n|--no-action] -p PID | snice -l | snice --list -/
import Lutils.Shared.Posix
import Lutils.Skill.Main

namespace Lutils

open Posix

private def previewSnice (pid level : String) : IO Unit := do
  let target ← processId pid
  discard (priority level)
  -- Signal zero checks the target without delivering a signal.
  sendSignal target 0
  IO.println target

private def snicePriority (args : List String) : IO Unit := do
  match args with
  | [level, "-n", "-p", pid]
  | [level, "--no-action", "-p", pid] => previewSnice pid level
  | ["-n", "-p", pid]
  | ["--no-action", "-p", pid] => previewSnice pid "4"
  | [level, "-p", pid] => changePriority pid level
  | ["-p", pid] => changePriority pid "4"
  | _ => invalid "expected [+PRIORITY] [-n|--no-action] -p PID, -l or --list"

def runSnice : Applet := fun prog args =>
  match args with
  | ["-l"] | ["--list"] => runSkill prog ["-l"]
  | _ =>
      command "snice [+PRIORITY] [-n|--no-action] -p PID | snice -l | snice --list"
        snicePriority prog args

/-- Standalone entry point for `snice`. -/
abbrev SniceApplet := AppletTag "snice" runSnice

end Lutils
