-- SPDX-License-Identifier: Apache-2.0
import Lutils.Dmesg.Log
import Lutils.Shared.Linux

namespace Lutils

def runDmesg : Applet := Linux.linuxApplet "dmesg [-r | -t | --time-format=notime] -F FILE" fun args => do
  let (mode, path) ← IO.ofExcept (Dmesg.parse args)
  match mode with
  | .raw => writeStdout (← readOperandBytes path)
  | .text hideTime => putStr (Dmesg.render hideTime (← readOperandText path))
  return exitOk

abbrev DmesgApplet := AppletTag "dmesg" runDmesg

end Lutils
