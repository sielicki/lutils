import Lutils.Shared.Linux

namespace Lutils

open Linux

private inductive SlabSort where
  | bytes
  | name
  | active
  | objects
  | size
  deriving BEq

private def slabSortKey (key : String) : IO SlabSort :=
  match key.toLower with
  | "n" => pure .name
  | "a" => pure .active
  | "o" => pure .objects
  | "s" => pure .size
  | _ => usageError

private def slabtopOptions (path : String) (sortBy : SlabSort) (args : List String) :
    IO (String × SlabSort) :=
  match args with
  | [] => pure (path, sortBy)
  | "-o" :: rest | "--once" :: rest => slabtopOptions path sortBy rest
  | "--file" :: file :: rest => slabtopOptions file sortBy rest
  | "-s" :: key :: rest | "--sort" :: key :: rest => do
      slabtopOptions path (← slabSortKey key) rest
  | arg :: rest => do
      if arg.startsWith "--sort=" then
        slabtopOptions path (← slabSortKey (arg.drop 7).copy) rest
      else if arg.startsWith "-s" then
        slabtopOptions path (← slabSortKey (arg.drop 2).copy) rest
      else usageError

/-- Show one slabinfo snapshot, largest total bytes first. Sort by ascending
name (n) or descending active objects (a), total objects (o) or object size (s). -/
def runSlabtop : Applet := linuxApplet "slabtop [-o] [-s a|n|o|s] [--file FILE]" fun args => do
  let (path, sortBy) ← slabtopOptions "/proc/slabinfo" .bytes args
  let mut caches := #[]
  for line in ← rows path do
    let name :: active :: count :: size :: _ := wordsOf line | continue
    if name == "#" || name == "slabinfo" then continue
    let objects ← number count
    let objSize ← number size
    let bytes := objects * objSize
    let key ← match sortBy with
      | .active => number active
      | .objects => pure objects
      | .size => pure objSize
      | .bytes | .name => pure bytes
    caches := caches.push (name, key, s!"{active} {count} {size} {bytes}")
  IO.println "NAME ACTIVE OBJS OBJ_BYTES TOTAL_BYTES"
  let sorted := caches.toList.mergeSort fun a b =>
    if sortBy == .name then decide (a.1 ≤ b.1) else decide (a.2.1 ≥ b.2.1)
  for (name, _, fields) in sorted do IO.println s!"{name} {fields}"
  return exitOk

abbrev SlabtopApplet := AppletTag "slabtop" runSlabtop

end Lutils
