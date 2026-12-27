-- SPDX-License-Identifier: Apache-2.0
/- od utility implementation. -/
import Lutils.Shared.Dump

namespace Lutils

def runOd : Applet := TextApplet.run "od [-b|-x|-t x1] [-A n|o|d|x] [FILE]..." fun args => do
  let opts ← TextApplet.parse args ["-b", "-x", "-v"] ["-A", "-t"]
  let address ← match opts.get "-A" "o" with
    | "n" => pure Dump.Address.none
    | "o" => pure .octal
    | "x" => pure (.hex 6)
    | "d" => pure .decimal
    | _ => throw (IO.userError "invalid address base")
  let style ← match opts.get "-t" (if opts.has "-b" then "o1" else if opts.has "-x" then "x2" else "o2") with
    | "o1" => pure Dump.Style.octBytes
    | "o2" => pure .octWords
    | "x1" => pure .hexBytes
    | "x2" => pure .hexWords
    | _ => throw (IO.userError "unsupported dump format")
  Dump.display opts.operands style address (opts.has "-v")
  return exitOk

/-- Standalone entry point for `od`. -/
abbrev OdApplet := AppletTag "od" runOd

end Lutils
