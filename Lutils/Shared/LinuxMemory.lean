-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils.Linux

/-- Numeric counters in /proc/meminfo and /proc/PID/status. -/
def counter (info : List String) (key : String) : IO Nat := do
  number ((wordsOf (← field info key)).headD "")

def memInfo : IO (List String) := rows "/proc/meminfo"

end Lutils.Linux
