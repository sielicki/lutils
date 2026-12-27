-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils
open Linux

private def policyName (n : Nat) : String :=
  let names := #["OTHER", "FIFO", "RR", "BATCH", "ISO", "IDLE", "DEADLINE"]
  names.getD n (toString n)

/-- Fields 40 and 41 of Linux proc_pid_stat give the real-time priority
and scheduler policy. A task name can contain spaces and parentheses. -/
def runChrt : Applet := linuxApplet "chrt -p PID" fun args => do
  let ["-p", operand] := args | usageError
  let pid ← number operand
  if pid == 0 || pid > 2147483647 then usageError
  let stat ← textAt s!"/proc/{pid}/stat"
  let fields := wordsOf ((stat.splitOn ") ").getLast?.getD "")
  let priority :: policy :: _ := fields.drop 37
    | throw (IO.userError "missing scheduling information")
  let value ← number priority
  let kind := policyName (← number policy)
  IO.println s!"pid {pid}'s current scheduling policy: SCHED_{kind}"
  IO.println s!"pid {pid}'s current scheduling priority: {value}"
  return exitOk

abbrev ChrtApplet := AppletTag "chrt" runChrt

end Lutils
