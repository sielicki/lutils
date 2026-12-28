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

private def optionError {α : Type} (message : String) : Except String α :=
  .error s!"{message}\n\nUsage: {slabtopUsage}"

private def slabSortKey (key : String) : Except String SlabSort :=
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
    Except String (String × SlabSort) :=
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
      if let some key := arg.dropPrefix? "--sort=" <|> arg.dropPrefix? "-s" then
        slabtopOptions path (← slabSortKey key.copy) rest
      else if arg.startsWith "--" then optionError s!"unrecognized option '{arg}'"
      else throw "invalid arguments (see --help)"

-- Only request extra slabinfo fields for keys that need them. Older saved
-- snapshots can contain just the first four columns.
private def objectsPerSlab : List String → Except String Nat
  | objects :: _ => parseNumber objects
  | _ => .error "missing slabinfo field"

private def pagesPerSlab : List String → Except String Nat
  | _ :: pages :: _ => parseNumber pages
  | _ => .error "missing slabinfo field"

namespace Slabtop

def utilization (active objects : Nat) : Nat := active * 100 / objects

/-- Truncation cannot rank a partly used cache as full. -/
theorem utilization_spec (active objects : Nat) (valid : active ≤ objects) (pos : 0 < objects) :
    utilization active objects ≤ 100 ∧ (utilization active objects = 100 ↔ active = objects) := by
  have bound : utilization active objects < 101 ↔ active * 100 < 101 * objects :=
    Nat.div_lt_iff_lt_mul pos
  have below : utilization active objects < 100 ↔ active * 100 < 100 * objects :=
    Nat.div_lt_iff_lt_mul pos
  omega

private structure Cache where
  name : String
  key : Nat
  fields : String
  deriving BEq

private def snapshot (sortBy : SlabSort) (lines : List String) : Except String (List Cache) := do
  let mut caches : Array Cache := #[]
  for line in lines do
    let name :: active :: count :: size :: extra := wordsOf line | continue
    if name == "#" || name == "slabinfo" then continue
    let objects ← parseNumber count
    let objSize ← parseNumber size
    let bytes := objects * objSize
    let key ← match sortBy with
      | .active => parseNumber active
      | .objects => pure objects
      | .size => pure objSize
      | .objectsPerSlab => objectsPerSlab extra
      | .pagesPerSlab => pagesPerSlab extra
      | .utilization => do
          if objects == 0 then pure 0 else pure (utilization (← parseNumber active) objects)
      | .slabs | .activeSlabs | .cacheSize => do
          let "slabdata" :: used :: total :: _ := extra.dropWhile (· != "slabdata")
            | throw "missing slabdata counts"
          if sortBy == .activeSlabs then parseNumber used
          else if sortBy == .slabs then parseNumber total
          -- Page size is constant across caches, so comparing pages suffices.
          else pure ((← parseNumber total) * (← pagesPerSlab extra))
      | .bytes | .name => pure bytes
    caches := caches.push ⟨name, key, s!"{active} {count} {size} {bytes}"⟩
  return caches.toList.mergeSort fun a b =>
    if sortBy == .name then decide (a.name ≤ b.name) else decide (a.key ≥ b.key)

#guard (slabtopOptions "/proc/slabinfo" .bytes ["-sn", "--file", "saved", "--sort=U"]).toOption ==
  some ("saved", .utilization)
#guard (objectsPerSlab ["9"]).toOption == some 9
#guard (pagesPerSlab ["?", "2"]).toOption == some 2
#guard (snapshot .utilization ["# name active objects", "empty ? 0 8", "brief 2 3 08"]).toOption ==
  some [⟨"brief", 66, "2 3 08 24"⟩, ⟨"empty", 0, "? 0 8 0"⟩]
#guard (snapshot .cacheSize ["a 1 4 64 4 1 : slabdata 1 2", "z 1 2 8 2 4 : slabdata 1 1"]).toOption ==
  some [⟨"z", 4, "1 2 8 16"⟩, ⟨"a", 2, "1 4 64 256"⟩]
#guard match snapshot .active ["a 1 2 8", "b ? bad size"] with
  | .error msg => msg == "invalid number: bad"
  | .ok _ => false
#guard match snapshot .pagesPerSlab ["brief 1 2 8"] with
  | .error msg => msg == "missing slabinfo field"
  | .ok _ => false

end Slabtop

/-- Show one slabinfo snapshot, sorting names ascending and numeric keys descending. -/
def runSlabtop : Applet := linuxApplet slabtopUsage fun args => do
  let (path, sortBy) ← IO.ofExcept (slabtopOptions "/proc/slabinfo" .bytes args)
  let caches ← IO.ofExcept (Slabtop.snapshot sortBy (← rows path))
  IO.println "NAME ACTIVE OBJS OBJ_BYTES TOTAL_BYTES"
  for cache in caches do IO.println s!"{cache.name} {cache.fields}"
  return exitOk

abbrev SlabtopApplet := AppletTag "slabtop" runSlabtop

end Lutils
