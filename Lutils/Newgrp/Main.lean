/- newgrp utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runNewgrp : Applet := command "newgrp GROUP" fun args => do
  let [group] := args | invalid "expected a group name"
  accountShell "group" group ""

/-- Multicall registration for `newgrp`. -/
abbrev NewgrpApplet := AppletTag "newgrp" runNewgrp

end Lutils
