/- snice utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runSnice : Applet := command "snice [+PRIORITY] -p PID" fun args => do
  match args with
  | [level, "-p", pid] => changePriority pid level
  | ["-p", pid] => changePriority pid "4"
  | _ => invalid "expected [+PRIORITY] -p PID"

/-- Multicall registration for `snice`. -/
abbrev SniceApplet := AppletTag "snice" runSnice

end Lutils
