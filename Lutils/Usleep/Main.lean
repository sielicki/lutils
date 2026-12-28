-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common
import Lutils.Shared.RoundUp
import Lutils.Shared.TimeUnits

namespace Lutils
namespace Usleep

private def microsPerMillisecond := TimeUnits.microsPerSecond / TimeUnits.millisPerSecond

/-- Lean sleeps in milliseconds. Round upward before narrowing to UInt32
so a positive sub-millisecond request still blocks. -/
def sleepMillis (us : Fin UInt32.size) : UInt32 :=
  (ceilDiv us.val microsPerMillisecond).toUInt32

/-- The requested delay is covered with less than one millisecond of rounding. -/
theorem sleepMillis_bounds (us : Fin UInt32.size) :
    us.val ≤ (sleepMillis us).toNat * 1000 ∧ (sleepMillis us).toNat * 1000 < us.val + 1000 := by
  have bounds := ceilDiv_bounds us.val (d := 1000) (by decide)
  have fits : us.val < 2 ^ 32 := us.isLt
  have exactMs : (sleepMillis us).toNat = ceilDiv us.val 1000 :=
    Nat.mod_eq_of_lt (show ceilDiv us.val 1000 < 2 ^ 32 by omega)
  rw [exactMs]
  exact bounds

private def parseDelay (raw : String) : Except String UInt32 := do
  let some us := raw.toNat? | throw s!"invalid microsecond count: {raw}"
  if fits : us < UInt32.size then return sleepMillis ⟨us, fits⟩
  else throw "microsecond count out of range"

#guard ["0", "1", "999", "1000", "1001", "4294967295"].map (fun s => (parseDelay s).toOption) ==
  [some 0, some 1, some 1, some 1, some 2, some 4294968]
#guard (parseDelay "4294967296").toOption.isNone

end Usleep

def runUsleep : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "usleep MICROSECONDS" args then return code
  let [raw] := args | do
    reportError prog "expected one microsecond count"
    return exitFail
  match Usleep.parseDelay raw with
  | .error reason =>
    reportError prog reason
    return exitFail
  | .ok delay =>
    IO.sleep delay
    return exitOk

abbrev UsleepApplet := AppletTag "usleep" runUsleep

end Lutils
