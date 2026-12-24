/- login utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

/-- `login [-p] -f CURRENT_USER` starts a preauthenticated shell for the caller.
The launcher already preserves the environment except for HOME, USER, LOGNAME
and SHELL, which it sets from the current account even with `-p`. -/
def runLogin : Applet := command "login [-p] -f CURRENT_USER" fun args => do
  match args with
  | ["-f", user] | ["-p", "-f", user] | ["-f", "-p", user]
  | ["-pf", user] | ["-fp", user] => accountShell "login" user ""
  | _ => invalid "only preauthenticated login [-p] -f CURRENT_USER is supported"

/-- Multicall registration for `login`. -/
abbrev LoginApplet := AppletTag "login" runLogin

end Lutils
