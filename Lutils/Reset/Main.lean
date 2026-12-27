-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Posix
import Lutils.Shared.Terminal

namespace Lutils

/-- Leave redirected output untouched, including the input tty settings. -/
def runReset : Applet := Posix.command "reset" fun args => do
  unless args.isEmpty do Posix.invalid "unexpected operand"
  if ← (← IO.getStdout).isTty then
    putStr "\x1bc\x1b(B\x1b[m\x1b[J\x1b[?25h"
    -- Recover interactive line editing without changing speeds or control keys.
    Terminal.updateFlags
      #[.echo, .echoe, .echok, .icanon, .iexten, .isig, .brkint, .icrnl, .ixon, .opost, .onlcr]
      #[.echonl, .noflsh, .tostop, .ignbrk, .igncr, .inlcr, .istrip, .ixoff, .parmrk]

abbrev ResetApplet := AppletTag "reset" runReset

end Lutils
