import Lutils.Shared.Linux
import Lutils.Shared.LinuxCpu

namespace Lutils

open Linux

def runChcpu : Applet := linuxApplet "chcpu [--list]" fun args => do
  unless args.isEmpty || args == ["--list"] do usageError
  let online ← cpuIds (← cpuSet "online")
  IO.println "CPU STATE"
  for id in ← cpuIds (← cpuSet "present") do
    let state := if online.contains id then "online" else "offline"
    IO.println s!"{id} {state}"
  return exitOk

abbrev ChcpuApplet := AppletTag "chcpu" runChcpu

end Lutils
