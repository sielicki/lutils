-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils.Linux

/-- Numeric counters in /proc/meminfo and /proc/PID/status. -/
def parseCounter (info : List String) (key : String) : Except String Nat := do
  let raw ← requireField info key
  parseNumber ((wordsOf raw).headD "")

/-- Optional counters read the same first word as required ones, ignoring units. -/
theorem parseCounter_toOption (info : List String) (key : String) :
    (parseCounter info key).toOption =
      (field? info key).bind (fun raw => ((wordsOf raw).headD "").toNat?) := by
  unfold parseCounter requireField
  cases field? info key with
  | none => rfl
  | some raw => exact parseNumber_toOption ((wordsOf raw).headD "")

#guard (parseCounter ["VmRSS:  27 kB", "VmRSS: 99 kB"] "VmRSS").toOption == some 27
#guard match parseCounter ["MemTotal: 1"] "MemFree" with
  | .error msg => msg == "missing field: MemFree"
  | _ => false
#guard match parseCounter ["MemFree: oops kB"] "MemFree" with
  | .error msg => msg == "invalid number: oops"
  | _ => false

def counter (info : List String) (key : String) : IO Nat := IO.ofExcept (parseCounter info key)

def memInfo : IO (List String) := rows "/proc/meminfo"

end Lutils.Linux
