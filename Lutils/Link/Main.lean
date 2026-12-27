-- SPDX-License-Identifier: Apache-2.0
/- Link utility implementation. -/
import Lutils.Shared.Link

namespace Lutils

private def linkPair : List String → Except OperandError (String × String)
  | [] => .error .missing
  | [src] => .error (.missingAfter src)
  | [src, dst] => .ok (src, dst)
  | _ :: _ :: extra :: _ => .error (.extra extra)

#guard (linkPair ["src", "dst"]).toOption == some ("src", "dst")
#guard (linkPair ["src", "dst", "extra"]).toOption.isNone

/-- Create a hard link at the exact destination without replacing an entry. -/
def runLink : Applet :=
  operandCommand "link FILE1 FILE2" linkPair fun prog (src, dst) => do
    try
      IO.FS.hardLink src dst
      return exitOk
    catch e =>
      reportError prog s!"cannot create link '{dst}' to '{src}': {describeError e}"
      return exitFail

/-- Standalone entry point for `link`. -/
abbrev LinkApplet := AppletTag "link" runLink

end Lutils
