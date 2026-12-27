-- SPDX-License-Identifier: Apache-2.0
import Lutils.Grep.Main

namespace Lutils

/-- Run grep with literal patterns by default. -/
def runFgrep : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "fgrep [OPTION]... PATTERNS [FILE]..." args then return code
  runGrep prog ("-F" :: args)

abbrev FgrepApplet := AppletTag "fgrep" runFgrep

end Lutils
