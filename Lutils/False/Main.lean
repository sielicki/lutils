-- SPDX-License-Identifier: Apache-2.0
/- False utility implementation. -/
import Lutils.Shared.Common

namespace Lutils

/-- `false`: do nothing, unsuccessfully. -/
def runFalse : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "false" args then return code
  return exitFail

/-- Standalone entry point for `false`. -/
abbrev FalseApplet := AppletTag "false" runFalse

end Lutils
