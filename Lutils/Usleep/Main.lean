-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils

/-- Lean sleeps in milliseconds. Round upward before narrowing to UInt32
so a positive sub-millisecond request still blocks. -/
def runUsleep : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "usleep MICROSECONDS" args then return code
  let [raw] := args | do
    reportError prog "expected one microsecond count"
    return exitFail
  let some us := raw.toNat? | do
    reportError prog s!"invalid microsecond count: {raw}"
    return exitFail
  if us > 4294967295 then
    reportError prog "microsecond count out of range"
    return exitFail
  IO.sleep ((us + 999) / 1000).toUInt32
  return exitOk

abbrev UsleepApplet := AppletTag "usleep" runUsleep

end Lutils
