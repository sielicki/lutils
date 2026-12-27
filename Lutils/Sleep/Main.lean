-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common
import Lutils.Shared.Duration

namespace Lutils

private def totalMs (operands : List String) : Except String Nat :=
  operands.foldlM (fun total arg => do
    if arg.startsWith "-" then throw s!"invalid option -- '{arg}'"
    let d ← Duration.parse arg
    return total + d.rounded) 0

#guard (totalMs ["0.0004", "0.0004", "1s"]).toOption == some 1000
#guard match totalMs ["bad", "-1"] with
  | .error msg => msg == "invalid time interval 'bad'"
  | _ => false

private def sleepMs (ms : Nat) : IO Unit := do
  let mut remaining := ms
  while remaining > 0 do
    let chunk := min remaining 60_000
    IO.sleep chunk.toUInt32
    remaining := remaining - chunk

/-- `sleep NUMBER[SUFFIX]...`: pause for the sum of the durations. -/
def runSleep : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "sleep NUMBER[SUFFIX]..." args then
    return code
  let (before, positional) := splitDoubleDash args
  let operands := before ++ positional
  if operands.isEmpty then
    reportError prog "missing operand"
    IO.eprintln s!"Usage: sleep NUMBER[SUFFIX]..."
    return exitFail
  match totalMs operands with
  | .error message =>
    reportError prog message
    return exitFail
  | .ok ms =>
    sleepMs ms
    return exitOk

/-- Standalone entry point for `sleep`. -/
abbrev SleepApplet := AppletTag "sleep" runSleep

end Lutils
