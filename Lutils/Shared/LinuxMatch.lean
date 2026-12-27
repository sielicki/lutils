-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.LinuxProcess

namespace Lutils.Linux

def matchingNames (names : List String) : IO (List ProcessRow) := do
  let self := (← IO.Process.getPID).toNat
  return (← processes).filter fun row => row.pid != self && names.contains row.name

/-- The kernel start time distinguishes a process from a reused PID. -/
def liveStart? (pid : Nat) : IO (Option String) := do
  let .ok line ← (textAt s!"/proc/{pid}/stat").toBaseIO | return none
  let fields := wordsOf ((line.splitOn ") ").getLast?.getD "")
  if fields.head? == some "Z" then return none
  return fields[19]?

end Lutils.Linux
