-- SPDX-License-Identifier: Apache-2.0
/- newgrp utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

/-- Shadow's group name rules, with the 32-byte limit used by the reference
build. A machine account may have a single trailing dollar sign. -/
private def validNewgrpName (name : String) : Bool :=
  let stem := if name.endsWith "$" then (name.dropEnd 1).copy else name
  name.utf8ByteSize <= 32 && !stem.isEmpty && !stem.startsWith "-" &&
    name != "." && name != ".." && !(name.toList.all Char.isDigit) &&
    stem.toList.all (fun c => c.isAlphanum || "._-".contains c)

/-- `newgrp [GROUP]` starts the account shell with the named group or the
current account's primary group, subject to the caller's kernel permissions. -/
def runNewgrp : Applet := command "newgrp [GROUP]" fun args => do
  match args with
  | [] => accountShell "primary-group" "" ""
  | [group] =>
      unless validNewgrpName group do invalid "provided group is not a valid group name"
      accountShell "group" group ""
  | _ => invalid "expected at most one group name"

/-- Standalone entry point for `newgrp`. -/
abbrev NewgrpApplet := AppletTag "newgrp" runNewgrp

end Lutils
