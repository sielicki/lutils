/- su utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

/-- `su CURRENT_USER [-c COMMAND | --command COMMAND | --command=COMMAND]`.
The option may also precede the user. No authentication or account changes. -/
def runSu : Applet := command "su CURRENT_USER [-c COMMAND | --command COMMAND | --command=COMMAND]" fun args => do
  match args with
  | [user] => accountShell "shell" user ""
  | ["-c", cmd, user] | ["--command", cmd, user]
  | [user, "-c", cmd] | [user, "--command", cmd] => accountShell "command" user cmd
  | [a, b] =>
      let (flag, user) := if a.startsWith "--command=" then (a, b) else (b, a)
      unless flag.startsWith "--command=" do invalid "expected --command=COMMAND"
      accountShell "command" user (flag.drop "--command=".length).toString
  | _ => invalid "expected a user and optional -c or --command argument"

/-- Multicall registration for `su`. -/
abbrev SuApplet := AppletTag "su" runSu

end Lutils
