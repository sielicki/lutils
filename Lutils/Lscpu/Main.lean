-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.LinuxCpu

namespace Lutils

open Linux

/-- Show a CPU summary, parse online CPU IDs, or list all present IDs in an extended table. -/
def runLscpu : Applet := linuxApplet "lscpu [-p=CPU | --parse=CPU | -e=CPU | --extended=CPU]" fun args => do
  match args with
  | ["--parse=CPU"] | ["-p=CPU"] =>
      let online ← cpuSet "online"
      IO.println "# The following is the parsable format, which can be fed to other"
      IO.println "# programs. Each different item in every column has an unique ID"
      IO.println "# starting usually from zero."
      IO.println "# CPU"
      for n in ← cpuIds online do IO.println n
  | ["--extended=CPU"] | ["-e=CPU"] =>
      let present ← cpuIds (← cpuSet "present")
      let labels := "CPU" :: present.map toString
      let width := labels.foldl (fun w label => max w label.length) 0
      for label in labels do IO.println (padLeft width ' ' label)
  | [] =>
      let online ← cpuSet "online"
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
