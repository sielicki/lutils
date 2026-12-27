-- SPDX-License-Identifier: Apache-2.0
import Lutils.Test.Main

namespace Lutils

/-- Evaluate arguments already split by the calling shell. -/
def runDoubleBracket : Applet := fun prog args => do
  match args.reverse with
  | "]]" :: rest => runTest prog rest.reverse
  | _ =>
    reportError prog "missing ]]"
    return exitUsage

abbrev DoubleBracketApplet := AppletTag "[[" runDoubleBracket

end Lutils
