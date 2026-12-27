-- SPDX-License-Identifier: Apache-2.0
/- su utility. -/
import Lutils.Shared.Posix
import Lutils.Shared.TextApplet

namespace Lutils

open Posix

/-- Run the current account's shell in the caller's session. Command options
may precede or follow the user name. No authentication or account changes. -/
def runSu : Applet := command
    ("su [-c COMMAND | -cCOMMAND | --command COMMAND | --command=COMMAND | " ++
     "--session-command COMMAND | --session-command=COMMAND] [--] CURRENT_USER") fun args => do
  let opts ← TextApplet.parse args [] ["-c", "--command", "--session-command"]
  let [user] := opts.operands | invalid "expected exactly one user"
  if user.isEmpty || user == "-" then invalid "expected a user name"
  match opts.options with
  | [] => accountShell (.su user none)
  | [(_, cmd)] => accountShell (.su user (some cmd))
  | _ => invalid "expected at most one command"

/-- Standalone entry point for `su`. -/
abbrev SuApplet := AppletTag "su" runSu

end Lutils
