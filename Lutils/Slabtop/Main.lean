import Lutils.Shared.Linux

namespace Lutils

open Linux

private def slabtopOptions (path : String) (byName : Bool) (args : List String) :
    IO (String × Bool) :=
  match args with
  | [] => pure (path, byName)
  | "-o" :: rest | "--once" :: rest => slabtopOptions path byName rest
  | "--file" :: file :: rest => slabtopOptions file byName rest
  | "-s" :: "n" :: rest | "--sort" :: "n" :: rest
  | "-sn" :: rest | "--sort=n" :: rest => slabtopOptions path true rest
  | _ => usageError

/-- Show one slabinfo snapshot, largest total bytes first. Use `-s n` or
`--sort n` for ascending cache names and `--file FILE` for a saved snapshot. -/
def runSlabtop : Applet := linuxApplet "slabtop [-o] [-s n] [--file FILE]" fun args => do
  let (path, byName) ← slabtopOptions "/proc/slabinfo" false args
  let mut caches := #[]
  for line in ← rows path do
    let name :: active :: count :: size :: _ := wordsOf line | continue
    if name == "#" || name == "slabinfo" then continue
    let bytes := (← number count) * (← number size)
    caches := caches.push (name, bytes, s!"{active} {count} {size} {bytes}")
  IO.println "NAME ACTIVE OBJS OBJ_BYTES TOTAL_BYTES"
  let sorted := caches.toList.mergeSort fun a b =>
    if byName then decide (a.1 ≤ b.1) else decide (a.2.1 ≥ b.2.1)
  for (name, _, fields) in sorted do IO.println s!"{name} {fields}"
  return exitOk

abbrev SlabtopApplet := AppletTag "slabtop" runSlabtop

end Lutils
