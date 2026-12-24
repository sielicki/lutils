import Lutils.Shared.Linux
import Lutils.Shared.LinuxMemory

namespace Lutils

open Linux

private def printHugePages (info : List String) : IO Unit := do
  for line in info do
    if line.contains "Huge" then IO.println line

/-- Usage: hugetop [-o|--once] [-n|--numa]. Print one snapshot, optionally per NUMA node. -/
def runHugetop : Applet := linuxApplet "hugetop [-o|--once] [-n|--numa]" fun args => do
  let mut numa := false
  for arg in args do
    match arg with
    | "-o" | "--once" => pure ()
    | "-n" | "--numa" | "-on" | "-no" => numa := true
    | _ => usageError
  if numa then
    let root := "/sys/devices/system/node"
    let names ← entries root
    let ids := names.filterMap fun n => if n.startsWith "node" then (n.drop 4).copy.toNat? else none
    for id in ids.mergeSort do
      printHugePages (← rows s!"{root}/node{id}/meminfo")
  else
    printHugePages (← memInfo)
  return exitOk

abbrev HugetopApplet := AppletTag "hugetop" runHugetop

end Lutils
