-- SPDX-License-Identifier: Apache-2.0
import Lutils.Hwclock.Query
import Lutils.Shared.TextApplet

namespace Lutils

def runHwclock : Applet :=
  TextApplet.run "hwclock [-r] [-u] [-f /dev/rtcN] [--sysroot DIR] (UTC)" fun args => do
    let path ← IO.ofExcept (Hwclock.queryPath args)
    let input ← IO.FS.readFile path
    IO.println (← IO.ofExcept (Hwclock.report input))
    return exitOk

abbrev HwclockApplet := AppletTag "hwclock" runHwclock

end Lutils
