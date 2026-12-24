/- login utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

/-- `login [-p] -f [--] CURRENT_USER` starts a preauthenticated shell for the caller.
The launcher already preserves the environment except for HOME, USER, LOGNAME
and SHELL, which it sets from the current account even with `-p`. -/
def runLogin : Applet := command "login [-p] -f [--] CURRENT_USER" fun args => do
  let operands ← match args with
    | "-p" :: "-f" :: rest | "-f" :: "-p" :: rest => pure rest
    | "-f" :: rest | "-pf" :: rest | "-fp" :: rest => pure rest
    | _ => invalid "only preauthenticated login [-p] -f [--] CURRENT_USER is supported"
  let user ← match operands with
    | [] | ["--"] | [""] | ["--", ""] => invalid "missing user name"
    | ["--", name] => pure name
    | [name] => do
        if name.startsWith "-" then invalid "unsupported option"
        pure name
    | _ => invalid "expected a single user name"
  accountShell "login" user ""

/-- Multicall registration for `login`. -/
abbrev LoginApplet := AppletTag "login" runLogin

end Lutils
