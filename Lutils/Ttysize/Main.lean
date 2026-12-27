-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Posix

namespace Lutils

/-- Posix.terminal returns rows first. ttysize prints columns first and
accepts width and height selectors in any order. -/
def runTtysize : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "ttysize [w|h]..." args then return code
  let (width, height) ← try
    let [h, w] := wordsOf (← Posix.terminal "size") | throw (IO.userError "invalid terminal size")
    pure (w, h)
  catch _ => pure ("80", "24")
  let fields := if args.isEmpty then ["w", "h"] else args
  let mut values := #[]
  for field in fields do
    if field.startsWith "w" then values := values.push width
    if field.startsWith "h" then values := values.push height
  IO.println (" ".intercalate values.toList)
  return exitOk

abbrev TtysizeApplet := AppletTag "ttysize" runTtysize

end Lutils
