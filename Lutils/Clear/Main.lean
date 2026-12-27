-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

def runClear : Applet := TextApplet.run "clear" fun _ => do
  putStr "\x1b[H\x1b[J"
  return exitOk

abbrev ClearApplet := AppletTag "clear" runClear

end Lutils
