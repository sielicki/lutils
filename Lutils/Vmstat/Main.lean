-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.ByteUnits
import Lutils.Shared.Linux
import Lutils.Shared.LinuxMemory

namespace Lutils

open Linux

namespace Vmstat

def statCounter (lines : List String) (key : String) : Except String Nat := do
  let some line := lines.find? (·.startsWith (key ++ " "))
    | throw s!"missing counter: {key}"
  -- /proc/stat's intr row has per-interrupt counts after the total.
  parseNumber ((wordsOf line).tail.headD "")

/-- Fall back to MemFree when MemAvailable is zero or exceeds MemTotal. -/
def used (total free available : Nat) : Nat :=
  total - (if available = 0 ∨ available > total then free else available)

theorem used_accounting (total free available : Nat) (h : free ≤ total) :
    used total free available +
      (if 0 < available ∧ available ≤ total then available else free) = total := by
  unfold used
  split <;> split <;> omega

structure Display where
  label : Char := 'K'
  bytes : Nat := ByteUnits.bytesPerKiB

def parseDisplay (arg : String) : Except String Display := do
  -- procps chooses the unit from the first character of the option argument.
  let label := arg.toList.headD '\x00'
  let bytes ← match label with
    | 'b' | 'B' => pure 1
    | 'k' => pure ByteUnits.bytesPerKB
    | 'K' => pure ByteUnits.bytesPerKiB
    | 'm' => pure ByteUnits.bytesPerMB
    | 'M' => pure ByteUnits.bytesPerMiB
    | _ => throw "-S requires k, K, m or M (default is KiB)"
  return { label, bytes }

def Display.scale (d : Display) (kib : Nat) : Nat := kib * ByteUnits.bytesPerKiB / d.bytes

theorem scale_default (kib : Nat) : Display.scale {} kib = kib :=
  Nat.mul_div_cancel kib (by decide : 0 < ByteUnits.bytesPerKiB)

#guard (statCounter ["intr_extra 999", "intr  23 17 6"] "intr").toOption == some 23
#guard match statCounter ["ctxt bogus"] "ctxt" with
  | .error msg => msg == "invalid number: bogus"
  | _ => false
#guard match statCounter ["intr_extra 9"] "intr" with
  | .error msg => msg == "missing counter: intr"
  | _ => false
#guard used 100 10 120 == 90
#guard (["b", "k", "K", "m", "M"].mapM parseDisplay).toOption.map (·.map Display.bytes) ==
  some [1, 1000, 1024, 1000000, 1048576]
#guard ((parseDisplay "MiB").toOption.map (·.scale 2047)) == some 1
#guard (parseDisplay "").toOption.isNone

end Vmstat

private def vmstatRow (value : Nat) (label : String) : IO Unit :=
  IO.println s!"{padLeft 13 ' ' (toString value)} {label}"

private def counterRow (lines : List String) (key label : String) : IO Unit := do
  vmstatRow (← IO.ofExcept (Vmstat.statCounter lines key)) label

private def vmstatSummary (display : Vmstat.Display) : IO Unit := do
  let info ← memInfo
  let stat ← rows "/proc/stat"
  let vm ← rows "/proc/vmstat"
  let total ← counter info "MemTotal"
  let free ← counter info "MemFree"
  let available ← counter info "MemAvailable"
  let swap ← counter info "SwapTotal"
  let swapFree ← counter info "SwapFree"
  -- Only memory and swap sizes change unit. Paging totals stay in KiB.
  let memoryRow := fun (kib : Nat) (label : String) =>
    vmstatRow (display.scale kib) s!"{display.label} {label}"
  memoryRow total "total memory"
  memoryRow (Vmstat.used total free available) "used memory"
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
  counterRow vm "pgpgin" "K paged in"
  counterRow vm "pgpgout" "K paged out"
  counterRow vm "pswpin" "pages swapped in"
  counterRow vm "pswpout" "pages swapped out"
  counterRow stat "intr" "interrupts"
  counterRow stat "ctxt" "CPU context switches"
  counterRow stat "btime" "boot time"
  counterRow stat "processes" "forks"

private def vmstatSnapshot (display : Vmstat.Display) (active : Bool) : IO Unit := do
  let info ← memInfo
  let stat ← rows "/proc/stat"
  let running ← IO.ofExcept (Vmstat.statCounter stat "procs_running")
  let blocked ← IO.ofExcept (Vmstat.statCounter stat "procs_blocked")
  let swapped := (← counter info "SwapTotal") - (← counter info "SwapFree")
  let extra ← if active then do
      pure [← counter info "Inactive", ← counter info "Active"]
    else do
      pure [← counter info "Buffers", (← counter info "Cached") + (← counter info "SReclaimable")]
  let memory := [swapped, ← counter info "MemFree"] ++ extra
  IO.println (if active then "r b swpd free inact active" else "r b swpd free buff cache")
  let values := [running, blocked] ++ memory.map display.scale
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
    let mut display : Vmstat.Display := {}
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
          display ← IO.ofExcept (Vmstat.parseDisplay (arg.drop (opt.length + 1)).copy)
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
          counterRow (← rows "/proc/stat") "processes" "forks"
          return exitOk
        | 'h' => IO.println vmstatUsage; return exitOk
        | 'V' => return ← versionAndExit prog
        | 'S' =>
          if more.isEmpty then
            let value :: remaining := rest | do
              if arg == "--unit" then return ← vmstatOptionError "option '--unit' requires an argument"
              return ← vmstatOptionError "option requires an argument -- 'S'"
            rest := remaining
            display ← IO.ofExcept (Vmstat.parseDisplay value)
          else
            display ← IO.ofExcept (Vmstat.parseDisplay (String.ofList more))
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
