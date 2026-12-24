/- login utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

/-- Preauthenticated mode only, with no change of user identity. -/
def runLogin : Applet := command "login -f CURRENT_USER" fun args => do
  let ["-f", user] := args | invalid "only preauthenticated login -f CURRENT_USER is supported"
  accountShell "login" user ""

/-- Multicall registration for `login`. -/
abbrev LoginApplet := AppletTag "login" runLogin

end Lutils
