-- SPDX-License-Identifier: Apache-2.0
/- whoami utility. -/
import Lutils.Shared.Link
import Lutils.Shared.Posix

namespace Lutils

open Posix

/-- `whoami [--]` prints the effective user name and accepts no operands. -/
def runWhoami : Applet := fun prog args => do
  match ← linkOperands prog "whoami [--]" args with
  | .error code => return code
  | .ok (extra :: _) => linkUsageError prog s!"extra operand {← linkQuote extra}"
  | .ok [] => fieldCommand "whoami" "user" prog []

/-- Standalone entry point for `whoami`. -/
abbrev WhoamiApplet := AppletTag "whoami" runWhoami

end Lutils
