-- SPDX-License-Identifier: Apache-2.0
/- mesg [-v|--verbose] [--] [y|n] queries or sets write access on the first standard terminal. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runMesg : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "mesg [-v|--verbose] [--] [y|n]" args then return code
  let (before, after) := splitDoubleDash args
  let (flags, operands) := before.partition (fun arg => arg == "-v" || arg == "--verbose")
  try
    let op ← match operands ++ after with
      | [] => pure "mesg"
      | ["y"] => pure "y"
      | ["n"] => pure "n"
      | _ => invalid "expected y or n"
    let state ← terminal op
    if state.isEmpty then
      if !flags.isEmpty then reportError prog "no tty"
      return exitUsage
    if op == "mesg" then
      IO.println s!"is {state}"
    else if !flags.isEmpty then
      let access := if state == "y" then "allowed" else "denied"
      IO.println s!"write access to your terminal is {access}"
    return if state == "y" then exitOk else exitFail
  catch e =>
    reportError prog (describeError e)
    return exitUsage

/-- Standalone entry point for `mesg`. -/
abbrev MesgApplet := AppletTag "mesg" runMesg

end Lutils
