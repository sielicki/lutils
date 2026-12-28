-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.LinuxLoad
import Lutils.Shared.TimeUnits
import Lutils.Tload.Snapshot

namespace Lutils

def runTload : Applet := Linux.linuxApplet
    "tload [-s NUMBER | --scale NUMBER] [-d SECONDS | --delay SECONDS]" fun args => do
  let opts ← IO.ofExcept (Tload.parse args)
  repeat
    for line in Tload.snapshot opts.scale (← Linux.loads) do
      IO.println (← IO.ofExcept line)
    let some delay := opts.delay | return exitOk
    (← IO.getStdout).flush
    -- Sleep in one-second steps to avoid narrowing the total milliseconds.
    for _ in [:delay.val] do IO.sleep TimeUnits.millisPerSecond.toUInt32

abbrev TloadApplet := AppletTag "tload" runTload

end Lutils
