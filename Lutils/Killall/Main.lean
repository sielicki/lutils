-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.NamedSignal

namespace Lutils
open Posix

/-- Match literal Linux comm names. Validate every operand before acting. -/
def runKillall : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "killall [-q] [-SIGNAL] [--] NAME..." (args.take 1) then
    return code
  try
    let quiet := args.head? == some "-q"
    let args := if quiet then args.drop 1 else args
    let (sig, rest) := match args with
      | arg :: more =>
        if arg.startsWith "-" && arg != "--" then ((arg.drop 1).copy, more)
        else ("TERM", args)
      | [] => ("TERM", [])
    let number ← signalNumber sig
    let literal := rest.head? == some "--"
    let names := if literal then rest.drop 1 else rest
    if names.isEmpty then invalid "missing process name"
    for name in names do
      if name.isEmpty || (!literal && name.startsWith "-") then invalid "invalid process name"
    let mut failed := 0
    for name in names.eraseDups do
      if (← signalByName name number) == 0 then
        unless quiet do reportError prog s!"{name}: no process killed"
        failed := failed + 1
    return (min 255 failed).toUInt32
  catch e =>
    reportError prog (describeError e)
    return exitFail

abbrev KillallApplet := AppletTag "killall" runKillall

end Lutils
