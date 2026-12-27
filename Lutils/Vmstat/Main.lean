-- SPDX-License-Identifier: Apache-2.0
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

private structure VmstatUnit where
  label : Char := 'K'
  bytes : Nat := 1024

private def vmstatUnit (arg : String) : IO VmstatUnit := do
  -- procps chooses the unit from the first character of the option argument.
  let label := arg.toList.headD '\x00'
  let bytes ← match label with
    | 'b' | 'B' => pure 1
    | 'k' => pure 1000
    | 'K' => pure 1024
    | 'm' => pure 1000000
    | 'M' => pure 1048576
    | _ => throw (IO.userError "-S requires k, K, m or M (default is KiB)")
  return { label, bytes }

private def vmstatSummary (display : VmstatUnit) : IO Unit := do
  let info ← memInfo
  let stat ← rows "/proc/stat"
  let vm ← rows "/proc/vmstat"
  let total ← counter info "MemTotal"
  let free ← counter info "MemFree"
  let available ← counter info "MemAvailable"
  let used := total - (if available == 0 || available > total then free else available)
  let swap ← counter info "SwapTotal"
  let swapFree ← counter info "SwapFree"
  -- Only memory and swap sizes change unit. Paging totals stay in KiB.
  let memoryRow := fun (kib : Nat) (label : String) =>
    vmstatRow (kib * 1024 / display.bytes) s!"{display.label} {label}"
  memoryRow total "total memory"
  memoryRow used "used memory"
  memoryRow (← counter info "Active") "active memory"
  memoryRow (← counter info "Inactive") "inactive memory"
  memoryRow free "free memory"
  memoryRow (← counter info "Buffers") "buffer memory"
  -- procps labels the combined page cache and reclaimable slab as swap cache.
  memoryRow ((← counter info "Cached") + (← counter info "SReclaimable")) "swap cache"
  memoryRow swap "total swap"
  memoryRow (swap - swapFree) "used swap"
  memoryRow swapFree "free swap"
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

private def vmstatSnapshot (display : VmstatUnit) (active : Bool) : IO Unit := do
  let info ← memInfo
  let stat ← rows "/proc/stat"
  let running ← vmstatCounter stat "procs_running"
  let blocked ← vmstatCounter stat "procs_blocked"
  let swapped := (← counter info "SwapTotal") - (← counter info "SwapFree")
  let extra ← if active then do
      pure [← counter info "Inactive", ← counter info "Active"]
    else do
      pure [← counter info "Buffers", (← counter info "Cached") + (← counter info "SReclaimable")]
  let memory := [swapped, ← counter info "MemFree"] ++ extra
  IO.println (if active then "r b swpd free inact active" else "r b swpd free buff cache")
  let values := [running, blocked] ++ memory.map (fun kib => kib * 1024 / display.bytes)
  IO.println (" ".intercalate (values.map toString))

private def vmstatUsage := "\nUsage:\n vmstat [options]\n\nOptions:\n" ++
  " -a, --active           active/inactive memory\n" ++
  " -f, --forks            number of forks since boot\n" ++
  " -s, --stats            event counter statistics\n" ++
  " -S, --unit <char>      display unit (b, B, k, K, m or M)\n\n" ++
  " -h, --help     display this help and exit\n" ++
  " -V, --version  output version information and exit"

private def vmstatOptions : List (String × Char) :=
  [("--active", 'a'), ("--forks", 'f'), ("--stats", 's'),
   ("--unit", 'S'), ("--help", 'h'), ("--version", 'V')]

private def vmstatOptionError (message : String) : IO UInt32 :=
  throw (IO.userError s!"{message}\n{vmstatUsage}")

/-- Print one snapshot, the fork count since boot or a summary of VM counters. -/
def runVmstat : Applet := fun prog args => do
  try
    let mut summary := false
    let mut active := false
    let mut display : VmstatUnit := {}
    let mut rest := args
    repeat
      let arg :: tail := rest | break
      rest := tail
      if arg == "--" && tail.isEmpty then break
      if arg == "--" || arg == "-" || !arg.startsWith "-" then usageError
      let mut chars := arg.toList.tail
      if arg.startsWith "--" then
        let opt := (arg.splitOn "=").headD arg
        let some (_, flag) := vmstatOptions.find? (fun p => p.1 == opt)
          | return ← vmstatOptionError s!"unrecognized option '{arg}'"
        if arg != opt then
          if flag != 'S' then return ← vmstatOptionError s!"option '{opt}' doesn't allow an argument"
          display ← vmstatUnit (arg.drop (opt.length + 1)).copy
          continue
        chars := [flag]
      repeat
        let flag :: more := chars | break
        chars := more
        match flag with
        | 'a' => active := true
        | 's' => summary := true
        | 'f' =>
          -- procps prints the count and exits as soon as it encounters -f.
          vmstatRow (← vmstatCounter (← rows "/proc/stat") "processes") "forks"
          return exitOk
        | 'h' => IO.println vmstatUsage; return exitOk
        | 'V' => return ← versionAndExit prog
        | 'S' =>
          if more.isEmpty then
            let value :: remaining := rest | do
              if arg == "--unit" then return ← vmstatOptionError "option '--unit' requires an argument"
              return ← vmstatOptionError "option requires an argument -- 'S'"
            rest := remaining
            display ← vmstatUnit value
          else
            display ← vmstatUnit (String.ofList more)
          break
        | _ => return ← vmstatOptionError s!"invalid option -- '{flag}'"
    if summary then vmstatSummary display else vmstatSnapshot display active
    return exitOk
  catch e =>
    if isBrokenPipe e then return exitOk
    reportError prog (describeError e)
    return exitFail

abbrev VmstatApplet := AppletTag "vmstat" runVmstat

end Lutils
