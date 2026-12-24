/- Usage: snice [+PRIORITY] [-n|--no-action] -p PID -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

private def previewSnice (pid level : String) : IO Unit := do
  let target ← processId pid
  discard (priority level)
  -- Signal zero checks the target without delivering a signal.
  sendSignal target 0
  IO.println target

def runSnice : Applet := command "snice [+PRIORITY] [-n|--no-action] -p PID" fun args => do
  match args with
  | [level, "-n", "-p", pid]
  | [level, "--no-action", "-p", pid] => previewSnice pid level
  | ["-n", "-p", pid]
  | ["--no-action", "-p", pid] => previewSnice pid "4"
  | [level, "-p", pid] => changePriority pid level
  | ["-p", pid] => changePriority pid "4"
  | _ => invalid "expected [+PRIORITY] [-n|--no-action] -p PID"

/-- Multicall registration for `snice`. -/
abbrev SniceApplet := AppletTag "snice" runSnice

end Lutils
