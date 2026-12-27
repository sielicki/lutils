-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils.Linux

private def cpuRange (lo hi : Nat) : List Nat :=
  List.range' lo (hi + 1 - lo)

/-- Both endpoints are included. A reversed range contributes no IDs. -/
private theorem mem_cpuRange (lo hi cpu : Nat) :
    cpu ∈ cpuRange lo hi ↔ lo ≤ cpu ∧ cpu ≤ hi := by
  rw [cpuRange, List.mem_range'_1]
  omega

private def parseCpuPart (part : String) : Except String (List Nat) := do
  match part.splitOn "-" with
  | [one] => return [← parseNumber one]
  | [a, b] => return cpuRange (← parseNumber a) (← parseNumber b)
  | _ => throw "invalid arguments (see --help)"

/-- Expand comma-separated CPU ranges in input order, retaining repeated IDs. -/
def parseCpuIds (text : String) : Except String (List Nat) :=
  List.flatten <$> (text.splitOn ",").mapM parseCpuPart

#guard (parseCpuIds "4,1-3,2,3-3").toOption == some [4, 1, 2, 3, 2, 3]
#guard (parseCpuIds "7-5,0").toOption == some [0]
#guard match parseCpuIds "1,bad-end,2-3-4" with
  | .error msg => msg == "invalid number: bad"
  | .ok _ => false
#guard match parseCpuIds "2-" with
  | .error msg => msg == "invalid number: "
  | .ok _ => false
#guard match parseCpuIds "1-2-3" with
  | .error msg => msg == "invalid arguments (see --help)"
  | .ok _ => false

def cpuIds (text : String) : IO (List Nat) := IO.ofExcept (parseCpuIds text)

def cpuSet (name : String) : IO String := textAt ("/sys/devices/system/cpu/" ++ name)

end Lutils.Linux
