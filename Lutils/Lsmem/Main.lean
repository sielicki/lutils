-- SPDX-License-Identifier: Apache-2.0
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

private def address (n : Nat) : String :=
  "0x" ++ padLeft 16 '0' (String.ofList (Nat.toDigits 16 n))

private def humanSize (bytes : Nat) : String := Id.run do
  let mut scale := 1
  let mut suffix := "B"
  for unit in ["K", "M", "G", "T", "P", "E"] do
    if bytes < scale * 1024 then break
    scale := scale * 1024
    suffix := unit
  let tenths := (10 * bytes + scale / 2) / scale
  if tenths % 10 == 0 then return s!"{tenths / 10}{suffix}"
  return s!"{tenths / 10}.{tenths % 10}{suffix}"

private def summaryLine (label value : String) : IO Unit :=
  IO.println (label ++ padLeft (33 - label.length) ' ' "" ++ padLeft 5 ' ' value)

private def printRanges (root : String) (ids : List Nat) (size : Nat) (headings : Bool) : IO Unit := do
  let some initial := ids.head? | throw (IO.userError s!"Failed to read {root}")
  let printRange (start stop : Nat) :=
    IO.println s!"{address (start * size)}-{address ((stop + 1) * size - 1)}"
  if headings then IO.println "RANGE"
  let mut first := initial
  let mut last := initial
  let mut online := 0
  for id in ids do
    -- With RANGE alone, only gaps in block numbers split the output.
    if id > last + 1 then
      printRange first last
      first := id
    last := id
    let state ← try textAt s!"{root}/memory{id}/state" catch _ => pure ""
    if state == "online" then online := online + size
  printRange first last
  IO.println ""
  summaryLine "Memory block size:" (humanSize size)
  summaryLine "Total online memory:" (humanSize online)
  summaryLine "Total offline memory:" (humanSize (ids.length * size - online))
  let mode ← try textAt "/sys/module/memory_hotplug/parameters/memmap_on_memory" catch _ => pure ""
  match mode with
  | "Y" => summaryLine "Memmap on memory parameter:" "yes"
  | "N" => summaryLine "Memmap on memory parameter:" "no"
  | "force" => summaryLine "Memmap on memory parameter:" "force"
  | _ => pure ()

/-- List memory blocks. Use -n or --noheadings to omit the header, including with -o RANGE. -/
def runLsmem : Applet := linuxApplet "lsmem [-n | --noheadings] [-o RANGE | --output RANGE]" fun args => do
  let (headings, onlyRange) ← parseOptions args true false
  let root := "/sys/devices/system/memory"
  let size ← blockSize (← textAt (root ++ "/block_size_bytes"))
  let names ← entries root
  let ids := names.filterMap fun n => if n.startsWith "memory" then (n.drop 6).copy.toNat? else none
  if onlyRange then
    printRanges root ids.mergeSort size headings
    return exitOk
  if headings then IO.println "RANGE STATE BLOCK"
  for id in ids.mergeSort do
    let span := s!"{id * size}-{(id + 1) * size - 1}"
    let state ← textAt s!"{root}/memory{id}/state"
    IO.println s!"{span} {state} {id}"
  return exitOk

abbrev LsmemApplet := AppletTag "lsmem" runLsmem

end Lutils
