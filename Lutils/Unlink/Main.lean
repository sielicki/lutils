-- SPDX-License-Identifier: Apache-2.0
/- Unlink utility implementation. -/
import Lutils.Shared.Link

namespace Lutils

/-- Remove exactly one directory entry without following its final symlink. -/
def runUnlink : Applet := fun prog args => do
  let operands ← linkOperands prog "unlink FILE" args
  let files ← match operands with
    | .ok files => pure files
    | .error code => return code
  match files with
  | [] => linkUsageError prog "missing operand"
  | _ :: extra :: _ => linkUsageError prog s!"extra operand {← linkQuote extra}"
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

/-- Standalone entry point for `unlink`. -/
abbrev UnlinkApplet := AppletTag "unlink" runUnlink

end Lutils
