import Lutils.Shared.Linux
import Lutils.Shared.LinuxMemory

namespace Lutils

open Linux

def runFree : Applet := linuxApplet "free [-b|-k|-m|-g]" fun args => do
  let scale ← match args with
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
  let values := [total, total - avail, ← counter info "MemFree", ← counter info "Shmem", cached, avail]
  IO.println ("Mem: " ++ render values)
  IO.println ("Swap: " ++ render [swap, swap - unused, unused])
  return exitOk

abbrev FreeApplet := AppletTag "free" runFree

end Lutils
