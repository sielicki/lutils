/- mesg utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runMesg : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "mesg [y|n]" args then return code
  try
    match args with
    | [] =>
        let state ← terminal "mesg"
        IO.println s!"is {state}"
        return if state == "y" then exitOk else exitFail
    | ["y"] | ["n"] =>
        discard (terminal (args.headD "n"))
        return if args == ["y"] then exitOk else exitFail
    | _ => invalid "expected y or n"
  catch e =>
    reportError prog (describeError e)
    return exitUsage

/-- Multicall registration for `mesg`. -/
abbrev MesgApplet := AppletTag "mesg" runMesg

end Lutils
