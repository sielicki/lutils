import Lutils.Shared.Linux
import Lutils.Shared.LinuxMemory

namespace Lutils

open Linux

private def expandFreeOption (arg : String) : List String :=
  if arg.startsWith "-" && !arg.startsWith "--" && arg.length > 2 then
    arg.toList.tail.map fun c => "-" ++ String.singleton c
  else [arg]

/-- Wide mode splits buffers from cache before converting each column to the requested unit. -/
def runFree : Applet := linuxApplet "free [-b|-k|-m|-g] [-t|--total] [-w|--wide]" fun args => do
  let (totals, rest) := (args.flatMap expandFreeOption).partition fun arg => arg == "-t" || arg == "--total"
  let (wideFlags, units) := rest.partition fun arg => arg == "-w" || arg == "--wide"
  let wide := !wideFlags.isEmpty
  let scale ← match units with
    | ["-b"] | ["--bytes"] => pure 1
    | [] | ["-k"] | ["--kibi"] => pure 1024
    | ["-m"] | ["--mebi"] => pure (1024^2)
    | ["-g"] | ["--gibi"] => pure (1024^3)
    | _ => usageError
  let info ← memInfo
  let total ← counter info "MemTotal"
  let avail ← counter info "MemAvailable"
  let buffers ← counter info "Buffers"
  let cached := (← counter info "Cached") + (← counter info "SReclaimable")
  let cacheColumns := if wide then [buffers, cached] else [buffers + cached]
  let swap ← counter info "SwapTotal"
  let unused ← counter info "SwapFree"
  let render := fun (values : List Nat) => " ".intercalate (values.map fun n => toString (n * 1024 / scale))
  let cacheHeader := if wide then "buffers cache" else "buff/cache"
  IO.println s!"     total used free shared {cacheHeader} available"
  let memory := [total, total - avail, ← counter info "MemFree"]
  let swapValues := [swap, swap - unused, unused]
  IO.println ("Mem: " ++ render (memory ++ [← counter info "Shmem"] ++ cacheColumns ++ [avail]))
  IO.println ("Swap: " ++ render swapValues)
  unless totals.isEmpty do
    IO.println ("Total: " ++ render (List.zipWith (· + ·) memory swapValues))
  return exitOk

abbrev FreeApplet := AppletTag "free" runFree

end Lutils
