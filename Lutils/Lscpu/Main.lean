import Lutils.Shared.Linux
import Lutils.Shared.LinuxCpu

namespace Lutils

open Linux

def runLscpu : Applet := linuxApplet "lscpu [--parse=CPU]" fun args => do
  let online ← cpuSet "online"
  match args with
  | ["--parse=CPU"] | ["-p=CPU"] =>
      IO.println "# CPU"
      for n in ← cpuIds online do IO.println n
  | [] =>
      let info ← rows "/proc/cpuinfo"
      IO.println s!"Architecture: {architecture}"
      IO.println s!"CPU(s): {(← cpuIds (← cpuSet "present")).length}"
      IO.println s!"On-line CPU(s) list: {online}"
      for key in ["vendor_id", "model name", "cpu family", "cpu cores", "flags"] do
        if let some value := field? info key then IO.println s!"{key}: {value}"
  | _ => usageError
  return exitOk

abbrev LscpuApplet := AppletTag "lscpu" runLscpu

end Lutils
