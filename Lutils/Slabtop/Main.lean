import Lutils.Shared.Linux

namespace Lutils

open Linux

def runSlabtop : Applet := linuxApplet "slabtop [-o] [--file FILE]" fun args => do
  let path ← match args with
    | [] | ["-o"] | ["--once"] => pure "/proc/slabinfo"
    | ["--file", path] => pure path
    | _ => usageError
  let mut caches := #[]
  for line in ← rows path do
    let name :: active :: count :: size :: _ := wordsOf line | continue
    if name == "#" || name == "slabinfo" then continue
    let bytes := (← number count) * (← number size)
    caches := caches.push (bytes, s!"{name} {active} {count} {size} {bytes}")
  IO.println "NAME ACTIVE OBJS OBJ_BYTES TOTAL_BYTES"
  for (_, line) in caches.toList.mergeSort (fun a b => a.1 >= b.1) do IO.println line
  return exitOk

abbrev SlabtopApplet := AppletTag "slabtop" runSlabtop

end Lutils
