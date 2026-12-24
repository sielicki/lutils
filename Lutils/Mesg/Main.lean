/- mesg [-v|--verbose] [--] [y|n] queries or sets write access on the stderr terminal. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runMesg : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "mesg [-v|--verbose] [--] [y|n]" args then return code
  let (before, after) := splitDoubleDash args
  let (flags, operands) := before.partition (fun arg => arg == "-v" || arg == "--verbose")
  try
    match operands ++ after with
    | [] =>
        let state ← terminal "mesg"
        IO.println s!"is {state}"
        return if state == "y" then exitOk else exitFail
    | [state] =>
        unless state == "y" || state == "n" do invalid "expected y or n"
        discard (terminal state)
        if !flags.isEmpty then
          let access := if state == "y" then "allowed" else "denied"
          IO.println s!"write access to your terminal is {access}"
        return if state == "y" then exitOk else exitFail
    | _ => invalid "expected y or n"
  catch e =>
    reportError prog (describeError e)
    return exitUsage

/-- Multicall registration for `mesg`. -/
abbrev MesgApplet := AppletTag "mesg" runMesg

end Lutils
