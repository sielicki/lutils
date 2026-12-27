-- SPDX-License-Identifier: Apache-2.0
/- Link utility implementation. -/
import Lutils.Shared.Link

namespace Lutils

/-- Create a hard link at the exact destination without replacing an entry. -/
def runLink : Applet := fun prog args => do
  let operands ← linkOperands prog "link FILE1 FILE2" args
  let files ← match operands with
    | .ok files => pure files
    | .error code => return code
  match files with
  | [] => linkUsageError prog "missing operand"
  | [src] => linkUsageError prog s!"missing operand after {← linkQuote src}"
  | _ :: _ :: extra :: _ => linkUsageError prog s!"extra operand {← linkQuote extra}"
  | [src, dst] =>
      try
        IO.FS.hardLink src dst
        return exitOk
      catch e =>
        reportError prog s!"cannot create link '{dst}' to '{src}': {describeError e}"
        return exitFail

/-- Standalone entry point for `link`. -/
abbrev LinkApplet := AppletTag "link" runLink

end Lutils
