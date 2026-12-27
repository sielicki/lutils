-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.LinuxCpu

namespace Lutils

open Linux

def runNproc : Applet := linuxApplet "nproc [--all] [--ignore=N]" fun args => do
  let mut all := false
  let mut ignore := 0
  for arg in args do
    if arg == "--all" then all := true
    else if arg.startsWith "--ignore=" then ignore ← number (arg.drop 9).copy
    else usageError
  let ranges ← if all then cpuSet "present" else field (← rows "/proc/self/status") "Cpus_allowed_list"
  let count := (← cpuIds ranges).length
  IO.println (max 1 (count - ignore))
  return exitOk

abbrev NprocApplet := AppletTag "nproc" runNproc

end Lutils
