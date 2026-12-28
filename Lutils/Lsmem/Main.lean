-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.MemorySize

namespace Lutils

open Linux

namespace Lsmem

private def hexDigits := "0123456789abcdef".toList
private def radix := hexDigits.length

def blockSize (hex : String) : Except String Nat := do
  let mut size := 0
  for c in hex.toLower.toList do
    let digit := hexDigits.idxOf c
    if digit >= radix then throw "invalid memory block size"
    size := size * radix + digit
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

private def addressDigits := 16

private def address (n : Nat) : String :=
  "0x" ++ padLeft addressDigits '0' (String.ofList (Nat.toDigits Lsmem.radix n))

private def summaryLine (label value : String) : IO Unit :=
  let labelWidth := 33
  let valueWidth := 5
  IO.println (label ++ padLeft (labelWidth - label.length) ' ' "" ++ padLeft valueWidth ' ' value)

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
  summaryLine "Memory block size:" (MemorySize.render size)
  summaryLine "Total online memory:" (MemorySize.render online)
  summaryLine "Total offline memory:" (MemorySize.render (ids.length * size - online))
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
  let ids := names.filterMap fun n => (n.dropPrefix? "memory").bind (·.copy.toNat?)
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
