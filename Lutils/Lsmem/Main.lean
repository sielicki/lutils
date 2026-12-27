-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

namespace Lsmem

def blockSize (hex : String) : Except String Nat := do
  let mut size := 0
  for c in hex.toLower.toList do
    let digit := "0123456789abcdef".toList.idxOf c
    if digit >= 16 then throw "invalid memory block size"
    size := size * 16 + digit
  return size

structure Options where
  headings : Bool := true
  onlyRange : Bool := false

def parseOptions (args : List String) (opts : Options := {}) : Option Options :=
  match args with
  | [] => some opts
  | "-n" :: rest | "--noheadings" :: rest => parseOptions rest { opts with headings := false }
  | "-o" :: "RANGE" :: rest | "--output" :: "RANGE" :: rest =>
      if opts.onlyRange then none else parseOptions rest { opts with onlyRange := true }
  | _ => none

theorem option_order (rest : List String) :
    parseOptions ("-n" :: "-o" :: "RANGE" :: rest) =
      parseOptions ("-o" :: "RANGE" :: "-n" :: rest) := rfl

/-- Both output modes use inclusive addresses for the first and last block. -/
def byteRange (first stop size : Nat) : Nat × Nat :=
  (first * size, (stop + 1) * size - 1)

theorem byteRange_length (first stop size : Nat) (h : 0 < size) :
    (byteRange first stop size).2 + 1 - (byteRange first stop size).1 =
      (stop + 1 - first) * size := by
  simp only [byteRange, Nat.sub_mul, Nat.sub_add_cancel (Nat.mul_pos (Nat.succ_pos stop) h)]

#guard (blockSize "aF00").toOption == some 0xaf00
#guard (blockSize "100g").toOption.isNone
example : parseOptions ["--output", "RANGE", "-n"] = some ⟨false, true⟩ := rfl
#guard (parseOptions ["-o", "RANGE", "--output", "RANGE"]).isNone
#guard byteRange 3 5 4096 == (12288, 24575)

end Lsmem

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
    let (lo, hi) := Lsmem.byteRange start stop size
    IO.println s!"{address lo}-{address hi}"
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
  let some opts := Lsmem.parseOptions args | usageError
  let root := "/sys/devices/system/memory"
  let size ← IO.ofExcept (Lsmem.blockSize (← textAt (root ++ "/block_size_bytes")))
  let names ← entries root
  let ids := names.filterMap fun n => if n.startsWith "memory" then (n.drop 6).copy.toNat? else none
  if opts.onlyRange then
    printRanges root ids.mergeSort size opts.headings
    return exitOk
  if opts.headings then IO.println "RANGE STATE BLOCK"
  for id in ids.mergeSort do
    let (lo, hi) := Lsmem.byteRange id id size
    let state ← textAt s!"{root}/memory{id}/state"
    IO.println s!"{lo}-{hi} {state} {id}"
  return exitOk

abbrev LsmemApplet := AppletTag "lsmem" runLsmem

end Lutils
