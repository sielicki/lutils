/- su utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

/-- Use the calling account's shell. This program does not authenticate users. -/
def runSu : Applet := command "su CURRENT_USER [-c COMMAND]" fun args => do
  match args with
  | [user] => accountShell "shell" user ""
  | [user, "-c", cmd] | ["-c", cmd, user] => accountShell "command" user cmd
  | _ => invalid "expected a user and optional -c COMMAND"

/-- Multicall registration for `su`. -/
abbrev SuApplet := AppletTag "su" runSu

end Lutils
