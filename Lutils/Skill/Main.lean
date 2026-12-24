/- skill utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runSkill : Applet := command "skill [-SIGNAL] -p PID" fun args => do
  match args with
  | [flag, "-p", pid] => signalArgs [flag, pid]
  | ["-p", pid] => signalArgs [pid]
  | ["-l"] => signalArgs ["-l"]
  | _ => invalid "expected [-SIGNAL] -p PID"

/-- Multicall registration for `skill`. -/
abbrev SkillApplet := AppletTag "skill" runSkill

end Lutils
