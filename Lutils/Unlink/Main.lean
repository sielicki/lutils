/- Unlink utility implementation. -/
import Lutils.Shared.Common

namespace Lutils

private def unlinkUsageError (prog message : String) : IO UInt32 := do
  reportError prog message
  IO.eprintln s!"Try '{prog} --help' for more information."
  return exitFail

/-- Remove exactly one directory entry without following its final symlink. -/
def runUnlink : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "unlink FILE" args then return code
  let (before, positional) := splitDoubleDash args
  for arg in before do
    if arg.startsWith "--" then
      return ← unlinkUsageError prog s!"unrecognized option '{arg}'"
    if arg.startsWith "-" && arg != "-" then
      return ← unlinkUsageError prog s!"invalid option -- '{(arg.drop 1).take 1}'"
  match before ++ positional with
  | [] => unlinkUsageError prog "missing operand"
  | _ :: extra :: _ => unlinkUsageError prog s!"extra operand '{extra}'"
  | [file] =>
      try
        IO.FS.removeFile file
        return exitOk
      catch e =>
        let reason := match e with
          | .inappropriateType _ 21 _ => "Is a directory"
          | .inappropriateType _ 20 _ => "Not a directory"
          | _ => describeError e
        reportError prog s!"cannot unlink '{file}': {reason}"
        return exitFail

/-- Multicall registration for `unlink`. -/
abbrev UnlinkApplet := AppletTag "unlink" runUnlink

end Lutils
