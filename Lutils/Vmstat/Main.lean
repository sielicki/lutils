import Lutils.Shared.Linux
import Lutils.Shared.LinuxMemory

namespace Lutils

open Linux

/-- `vmstat` prints a snapshot, `-f`/`--forks` shows forks since boot, and
    `-s`/`--stats` shows memory and VM counters. -/
def runVmstat : Applet := linuxApplet "vmstat [-f | --forks | -s | --stats]" fun args => do
  match args with
  | ["-f"] | ["--forks"] =>
      let stat ← rows "/proc/stat"
      let some line := stat.find? (·.startsWith "processes ")
        | throw (IO.userError "missing processes counter in /proc/stat")
      let forks ← number ((wordsOf line).getLast?.getD "")
      IO.println s!"{padLeft 13 ' ' (toString forks)} forks"
  | ["-s"] | ["--stats"] =>
      let info ← memInfo
      for key in ["MemTotal", "MemFree", "Buffers", "Cached", "SwapTotal", "SwapFree"] do
        IO.println s!"{← counter info key} K {key}"
      for line in ← rows "/proc/vmstat" do
        if let [key, value] := wordsOf line then IO.println s!"{value} {key}"
  | [] =>
      let info ← memInfo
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
