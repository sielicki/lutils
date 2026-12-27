-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils.Linux

/-- Expand the comma-separated ranges in a Linux CPU list. -/
def cpuIds (text : String) : IO (List Nat) := do
  let mut ids := #[]
  for part in text.splitOn "," do
    match part.splitOn "-" with
    | [one] => ids := ids.push (← number one)
    | [a, b] =>
        let lo ← number a
        let hi ← number b
        for n in [lo:hi+1] do ids := ids.push n
    | _ => usageError
  return ids.toList

def cpuSet (name : String) : IO String := textAt ("/sys/devices/system/cpu/" ++ name)

end Lutils.Linux
