-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

private inductive SlabSort where
  | bytes
  | name
  | active
  | objects
  | size
  | objectsPerSlab
  | pagesPerSlab
  | slabs
  | activeSlabs
  | cacheSize
  | utilization
  deriving BEq

private def slabtopUsage := "slabtop [-o|--once] [-s KEY|--sort KEY] [--file FILE]\n" ++
  "Show one snapshot, largest total object bytes first by default.\n" ++
  "Sort keys: a active objects, b objects per slab, c cache size, l slabs,\n" ++
  "           n name, o objects, p pages per slab, s object size,\n" ++
  "           u cache utilization, v active slabs."

private def optionError {α : Type} (message : String) : IO α :=
  throw (IO.userError s!"{message}\n\nUsage: {slabtopUsage}")

private def slabSortKey (key : String) : IO SlabSort :=
  match key.toLower with
  | "n" => pure .name
  | "a" => pure .active
  | "o" => pure .objects
  | "s" => pure .size
  | "b" => pure .objectsPerSlab
  | "p" => pure .pagesPerSlab
  | "l" => pure .slabs
  | "v" => pure .activeSlabs
  | "c" => pure .cacheSize
  | "u" => pure .utilization
  | _ => optionError s!"invalid sort key '{key}'"

private def slabtopOptions (path : String) (sortBy : SlabSort) (args : List String) :
    IO (String × SlabSort) :=
  match args with
  | [] => pure (path, sortBy)
  | "-o" :: rest | "--once" :: rest => slabtopOptions path sortBy rest
  | "--file" :: file :: rest => slabtopOptions file sortBy rest
  | "-s" :: key :: rest | "--sort" :: key :: rest => do
      slabtopOptions path (← slabSortKey key) rest
  | ["-s"] => optionError "option requires an argument -- 's'"
  | ["--sort"] => optionError "option '--sort' requires an argument"
  | ["--file"] => optionError "option '--file' requires an argument"
  | arg :: rest => do
      if arg.startsWith "--sort=" then
        slabtopOptions path (← slabSortKey (arg.drop 7).copy) rest
      else if arg.startsWith "-s" then
        slabtopOptions path (← slabSortKey (arg.drop 2).copy) rest
      else if arg.startsWith "--" then optionError s!"unrecognized option '{arg}'"
      else usageError

-- Only request extra slabinfo fields for keys that need them. Older saved
-- snapshots can contain just the first four columns.
private def slabField (fields : List String) (index : Nat) : IO Nat := do
  let some value := fields[index]? | throw (IO.userError "missing slabinfo field")
  number value

/-- Show one slabinfo snapshot, sorting names ascending and numeric keys descending. -/
def runSlabtop : Applet := linuxApplet slabtopUsage fun args => do
  let (path, sortBy) ← slabtopOptions "/proc/slabinfo" .bytes args
  let mut caches := #[]
  for line in ← rows path do
    let name :: active :: count :: size :: extra := wordsOf line | continue
    if name == "#" || name == "slabinfo" then continue
    let objects ← number count
    let objSize ← number size
    let bytes := objects * objSize
    let key ← match sortBy with
      | .active => number active
      | .objects => pure objects
      | .size => pure objSize
      | .objectsPerSlab => slabField extra 0
      | .pagesPerSlab => slabField extra 1
      | .utilization => do
          if objects == 0 then pure 0 else pure ((← number active) * 100 / objects)
      | .slabs | .activeSlabs | .cacheSize => do
          let "slabdata" :: used :: total :: _ := extra.dropWhile (· != "slabdata")
            | throw (IO.userError "missing slabdata counts")
          if sortBy == .activeSlabs then number used
          else if sortBy == .slabs then number total
          -- Page size is constant across caches, so comparing pages suffices.
          else pure ((← number total) * (← slabField extra 1))
      | .bytes | .name => pure bytes
    caches := caches.push (name, key, s!"{active} {count} {size} {bytes}")
  IO.println "NAME ACTIVE OBJS OBJ_BYTES TOTAL_BYTES"
  let sorted := caches.toList.mergeSort fun a b =>
    if sortBy == .name then decide (a.1 ≤ b.1) else decide (a.2.1 ≥ b.2.1)
  for (name, _, fields) in sorted do IO.println s!"{name} {fields}"
  return exitOk

abbrev SlabtopApplet := AppletTag "slabtop" runSlabtop

end Lutils
