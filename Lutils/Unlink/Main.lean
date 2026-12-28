-- SPDX-License-Identifier: Apache-2.0
/- Unlink utility implementation. -/
import Lutils.Shared.Link

namespace Lutils

private def unlinkFile : List String → Except OperandError String
  | [] => .error .missing
  | [file] => .ok file
  | _ :: extra :: _ => .error (.extra extra)

#guard (unlinkFile ["-"]).toOption == some "-"
#guard (unlinkFile ["a", "b"]).toOption.isNone

/-- Remove exactly one directory entry without following its final symlink. -/
def runUnlink : Applet :=
  operandCommand "unlink FILE" unlinkFile fun prog file => do
    try
      IO.FS.removeFile file
      return exitOk
    catch e =>
      let reason := match e with
        | .inappropriateType _ Errno.eisdir _ => "Is a directory"
        | .inappropriateType _ Errno.enotdir _ => "Not a directory"
        | _ => describeError e
      reportError prog s!"cannot unlink '{file}': {reason}"
      return exitFail

/-- Standalone entry point for `unlink`. -/
abbrev UnlinkApplet := AppletTag "unlink" runUnlink

end Lutils
