import Lutils.Shared.Linux
import Lutils.Shared.LinuxMemory

namespace Lutils

open Linux

def runVmstat : Applet := linuxApplet "vmstat [-s]" fun args => do
  let info ← memInfo
  match args with
  | ["-s"] | ["--stats"] =>
      for key in ["MemTotal", "MemFree", "Buffers", "Cached", "SwapTotal", "SwapFree"] do
        IO.println s!"{← counter info key} K {key}"
      for line in ← rows "/proc/vmstat" do
        if let [key, value] := wordsOf line then IO.println s!"{value} {key}"
  | [] =>
      let stat ← rows "/proc/stat"
      let find := fun (key : String) =>
        ((stat.find? (·.startsWith (key ++ " "))).getD "").splitOn " " |>.getLast?.getD "-"
      IO.println "r b swpd free buff cache"
      let swapped := (← counter info "SwapTotal") - (← counter info "SwapFree")
      let memory := [swapped, ← counter info "MemFree", ← counter info "Buffers", ← counter info "Cached"]
      IO.println (" ".intercalate ([find "procs_running", find "procs_blocked"] ++ memory.map toString))
  | _ => usageError
  return exitOk

abbrev VmstatApplet := AppletTag "vmstat" runVmstat

end Lutils
