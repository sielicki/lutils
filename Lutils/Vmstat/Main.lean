import Lutils.Shared.Linux
import Lutils.Shared.LinuxMemory

namespace Lutils

open Linux

private def vmstatCounter (lines : List String) (key : String) : IO Nat := do
  let some line := lines.find? (·.startsWith (key ++ " "))
    | throw (IO.userError s!"missing counter: {key}")
  -- /proc/stat's intr row has per-interrupt counts after the total.
  number ((wordsOf line).tail.headD "")

private def vmstatRow (value : Nat) (label : String) : IO Unit :=
  IO.println s!"{padLeft 13 ' ' (toString value)} {label}"

private def vmstatSummary : IO Unit := do
  let info ← memInfo
  let stat ← rows "/proc/stat"
  let vm ← rows "/proc/vmstat"
  let total ← counter info "MemTotal"
  let free ← counter info "MemFree"
  let available ← counter info "MemAvailable"
  let used := total - (if available == 0 || available > total then free else available)
  let swap ← counter info "SwapTotal"
  let swapFree ← counter info "SwapFree"
  vmstatRow total "K total memory"
  vmstatRow used "K used memory"
  vmstatRow (← counter info "Active") "K active memory"
  vmstatRow (← counter info "Inactive") "K inactive memory"
  vmstatRow free "K free memory"
  vmstatRow (← counter info "Buffers") "K buffer memory"
  -- procps labels the combined page cache and reclaimable slab as swap cache.
  vmstatRow ((← counter info "Cached") + (← counter info "SReclaimable")) "K swap cache"
  vmstatRow swap "K total swap"
  vmstatRow (swap - swapFree) "K used swap"
  vmstatRow swapFree "K free swap"
  let some cpu := stat.find? (·.startsWith "cpu ")
    | throw (IO.userError "missing cpu counters in /proc/stat")
  let labels := ["non-nice user", "nice user", "system", "idle", "IO-wait", "IRQ",
                 "softirq", "stolen", "non-nice guest", "nice guest"]
  for (label, ticks) in labels.zip (wordsOf cpu).tail do
    vmstatRow (← number ticks) (label ++ " cpu ticks")
  vmstatRow (← vmstatCounter vm "pgpgin") "K paged in"
  vmstatRow (← vmstatCounter vm "pgpgout") "K paged out"
  vmstatRow (← vmstatCounter vm "pswpin") "pages swapped in"
  vmstatRow (← vmstatCounter vm "pswpout") "pages swapped out"
  vmstatRow (← vmstatCounter stat "intr") "interrupts"
  vmstatRow (← vmstatCounter stat "ctxt") "CPU context switches"
  vmstatRow (← vmstatCounter stat "btime") "boot time"
  vmstatRow (← vmstatCounter stat "processes") "forks"

/-- `vmstat` prints a snapshot, `-f`/`--forks` shows forks since boot, and
    `-s`/`--stats` shows memory and VM counters. -/
def runVmstat : Applet := linuxApplet "vmstat [-f | --forks | -s | --stats]" fun args => do
  match args with
  | ["-f"] | ["--forks"] =>
      let stat ← rows "/proc/stat"
      vmstatRow (← vmstatCounter stat "processes") "forks"
  | ["-s"] | ["--stats"] => vmstatSummary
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
