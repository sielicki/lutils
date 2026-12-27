-- SPDX-License-Identifier: Apache-2.0
/- login utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

/-- `login [-p] -f [--] CURRENT_USER` starts a preauthenticated shell for the caller.
By default only TERM is inherited. With `-p`, preserve the caller's environment
except for HOME, USER, LOGNAME and SHELL, which come from the current account. -/
def runLogin : Applet := command "login [-p] -f [--] CURRENT_USER" fun args => do
  let (preserve, operands) ← match args with
    | "-p" :: "-f" :: rest | "-f" :: "-p" :: rest
    | "-pf" :: rest | "-fp" :: rest => pure (true, rest)
    | "-f" :: rest => pure (false, rest)
    | _ => invalid "only preauthenticated login [-p] -f [--] CURRENT_USER is supported"
  let user ← match operands with
    | [] | ["--"] | [""] | ["--", ""] => invalid "missing user name"
    | ["--", name] => pure name
    | [name] => do
        if name.startsWith "-" then invalid "unsupported option"
        pure name
    | _ => invalid "expected a single user name"
  accountShell (.login user preserve)

/-- Standalone entry point for `login`. -/
abbrev LoginApplet := AppletTag "login" runLogin

end Lutils
