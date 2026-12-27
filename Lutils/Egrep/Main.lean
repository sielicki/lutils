-- SPDX-License-Identifier: Apache-2.0
import Lutils.Grep.Main

namespace Lutils

/-- Run grep with extended regular expressions by default. -/
def runEgrep : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "egrep [OPTION]... PATTERNS [FILE]..." args then return code
  runGrep prog ("-E" :: args)

abbrev EgrepApplet := AppletTag "egrep" runEgrep

end Lutils
