import Lutils.Shared.Linux
import Lutils.Shared.LinuxProcess

namespace Lutils

open Linux

def runTop : Applet := linuxApplet "top [-b] [-n 1] [-o RES]" fun args => do
  let rest := if args.head? == some "-b" then args.tail else args
  let rest := match rest with
    | "-n" :: "1" :: tail => tail
    | tail => tail
  unless rest.isEmpty || rest == ["-o", "RES"] do usageError
  let tasks ← processes
  IO.println s!"Tasks: {tasks.length}    Load: {← textAt "/proc/loadavg"}"
  IO.println processHeader
  for row in tasks.mergeSort (fun a b => a.rss >= b.rss) do IO.println (processColumns row)
  return exitOk

abbrev TopApplet := AppletTag "top" runTop

end Lutils
