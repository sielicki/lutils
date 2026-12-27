-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common
import Lutils.Shared.Terminal

namespace Lutils

/-- ttysize prints columns first by default and accepts selectors in any order. -/
private def ttyDimensions (rows columns : Nat) (args : List String) : String :=
  let fields := if args.isEmpty then ["w", "h"] else args
  " ".intercalate (fields.filterMap fun field =>
    if field.startsWith "w" then some (toString columns)
    else if field.startsWith "h" then some (toString rows) else none)

#guard ttyDimensions 43 117 [] == "117 43"
#guard ttyDimensions 43 117 ["height", "?", "w", "h"] == "43 117 43"

def runTtysize : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "ttysize [w|h]..." args then return code
  let (rows, columns) ← try Terminal.size catch _ => pure (24, 80)
  IO.println (ttyDimensions rows columns args)
  return exitOk

abbrev TtysizeApplet := AppletTag "ttysize" runTtysize

end Lutils
