-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Posix

namespace Lutils

/-- Leave redirected output untouched, including the input tty settings. -/
def runReset : Applet := Posix.command "reset" fun args => do
  unless args.isEmpty do Posix.invalid "unexpected operand"
  if ← (← IO.getStdout).isTty then
    putStr "\x1bc\x1b(B\x1b[m\x1b[J\x1b[?25h"
    discard (Posix.terminal "reset")

abbrev ResetApplet := AppletTag "reset" runReset

end Lutils
