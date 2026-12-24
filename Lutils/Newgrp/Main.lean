/- newgrp utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

/-- `newgrp [GROUP]` starts the account shell with the named group or the
current account's primary group, subject to the caller's kernel permissions. -/
def runNewgrp : Applet := command "newgrp [GROUP]" fun args => do
  match args with
  | [] => accountShell "primary-group" "" ""
  | [group] => accountShell "group" group ""
  | _ => invalid "expected at most one group name"

/-- Multicall registration for `newgrp`. -/
abbrev NewgrpApplet := AppletTag "newgrp" runNewgrp

end Lutils
