/- Link utility implementation. -/
import Lutils.Shared.Common

namespace Lutils

private def linkUsageError (prog message : String) : IO UInt32 := do
  reportError prog message
  IO.eprintln s!"Try '{prog} --help' for more information."
  return exitFail

/-- Create a hard link at the exact destination without replacing an entry. -/
def runLink : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "link FILE1 FILE2" args then return code
  let (before, positional) := splitDoubleDash args
  for arg in before do
    if arg.startsWith "--" then
      return ← linkUsageError prog s!"unrecognized option '{arg}'"
    if arg.startsWith "-" && arg != "-" then
      return ← linkUsageError prog s!"invalid option -- '{(arg.drop 1).take 1}'"
  match before ++ positional with
  | [] => linkUsageError prog "missing operand"
  | [src] => linkUsageError prog s!"missing operand after '{src}'"
  | _ :: _ :: extra :: _ => linkUsageError prog s!"extra operand '{extra}'"
  | [src, dst] =>
      try
        IO.FS.hardLink src dst
        return exitOk
      catch e =>
        reportError prog s!"cannot create link '{dst}' to '{src}': {describeError e}"
        return exitFail

/-- Multicall registration for `link`. -/
abbrev LinkApplet := AppletTag "link" runLink

end Lutils
