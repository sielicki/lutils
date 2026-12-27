-- SPDX-License-Identifier: Apache-2.0
import Lutils.Hexdump.Main

namespace Lutils

/-- Use hexdump's canonical hexadecimal and ASCII display. -/
def runHd : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "hd [-v] [FILE]..." args then return code
  runHexdump prog ("-C" :: args)

abbrev HdApplet := AppletTag "hd" runHd

end Lutils
