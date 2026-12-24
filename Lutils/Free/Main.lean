import Lutils.Shared.Linux
import Lutils.Shared.LinuxMemory

namespace Lutils

open Linux

/-- `free [-b|-k|-m|-g] [-t|--total]` adds a combined memory and swap row with -t. -/
def runFree : Applet := linuxApplet "free [-b|-k|-m|-g] [-t|--total]" fun args => do
  let (totals, units) := args.partition fun arg => arg == "-t" || arg == "--total"
  let scale ← match units with
    | ["-b"] | ["--bytes"] => pure 1
    | [] | ["-k"] | ["--kibi"] => pure 1024
    | ["-m"] | ["--mebi"] => pure (1024^2)
    | ["-g"] | ["--gibi"] => pure (1024^3)
    | _ => usageError
  let info ← memInfo
  let total ← counter info "MemTotal"
  let avail ← counter info "MemAvailable"
  let cached := (← counter info "Cached") + (← counter info "SReclaimable") + (← counter info "Buffers")
  let swap ← counter info "SwapTotal"
  let unused ← counter info "SwapFree"
  let render := fun (values : List Nat) => " ".intercalate (values.map fun n => toString (n * 1024 / scale))
  IO.println "     total used free shared buff/cache available"
  let memory := [total, total - avail, ← counter info "MemFree"]
  let swapValues := [swap, swap - unused, unused]
  IO.println ("Mem: " ++ render (memory ++ [← counter info "Shmem", cached, avail]))
  IO.println ("Swap: " ++ render swapValues)
  unless totals.isEmpty do
    IO.println ("Total: " ++ render (List.zipWith (· + ·) memory swapValues))
  return exitOk

abbrev FreeApplet := AppletTag "free" runFree

end Lutils
