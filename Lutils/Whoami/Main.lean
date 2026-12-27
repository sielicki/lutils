-- SPDX-License-Identifier: Apache-2.0
/- whoami utility. -/
import Lutils.Shared.Link
import Lutils.Shared.Posix

namespace Lutils

open Posix

private def noOperands : List String → Except OperandError Unit
  | [] => .ok ()
  | extra :: _ => .error (.extra extra)

/-- `whoami [--]` prints the effective user name and accepts no operands. -/
def runWhoami : Applet :=
  operandCommand "whoami [--]" noOperands fun prog _ =>
    fieldCommand "whoami" "user" prog []

/-- Standalone entry point for `whoami`. -/
abbrev WhoamiApplet := AppletTag "whoami" runWhoami

end Lutils
