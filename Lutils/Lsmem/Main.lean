import Lutils.Shared.Linux

namespace Lutils

open Linux

private def blockSize (hex : String) : IO Nat := do
  let mut size := 0
  for c in hex.toLower.toList do
    let digit := "0123456789abcdef".toList.idxOf c
    if digit >= 16 then throw (IO.userError "invalid memory block size")
    size := size * 16 + digit
  return size

private def parseOptions (args : List String) (headings onlyRange : Bool) : IO (Bool × Bool) :=
  match args with
  | [] => pure (headings, onlyRange)
  | "-n" :: rest | "--noheadings" :: rest => parseOptions rest false onlyRange
  | "-o" :: "RANGE" :: rest | "--output" :: "RANGE" :: rest =>
      if onlyRange then usageError else parseOptions rest headings true
  | _ => usageError

/-- List memory blocks. Use -n or --noheadings to omit the header, including with -o RANGE. -/
def runLsmem : Applet := linuxApplet "lsmem [-n | --noheadings] [-o RANGE | --output RANGE]" fun args => do
  let (headings, onlyRange) ← parseOptions args true false
  let root := "/sys/devices/system/memory"
  let size ← blockSize (← textAt (root ++ "/block_size_bytes"))
  let names ← entries root
  let ids := names.filterMap fun n => if n.startsWith "memory" then (n.drop 6).copy.toNat? else none
  if headings then IO.println (if onlyRange then "RANGE" else "RANGE STATE BLOCK")
  for id in ids.mergeSort do
    let span := s!"{id * size}-{(id + 1) * size - 1}"
    if onlyRange then IO.println span
    else
      let state ← textAt s!"{root}/memory{id}/state"
      IO.println s!"{span} {state} {id}"
  return exitOk

abbrev LsmemApplet := AppletTag "lsmem" runLsmem

end Lutils
