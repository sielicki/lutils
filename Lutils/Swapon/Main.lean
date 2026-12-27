-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.TextApplet

namespace Lutils

open Linux

private def swapColumns := ["NAME", "TYPE", "SIZE", "USED", "PRIO"]

private def swapSize (kib : Nat) (bytes : Bool) : String := Id.run do
  if bytes then return toString (kib * 1024)
  if kib == 0 then return "0B"
  let mut scale := 1
  for unit in ["K", "M", "G", "T", "P", "E"] do
    if kib < 1024 * scale || unit == "E" then
      let tenths := (kib * 10 + scale / 2) / scale
      if tenths % 10 == 0 then return s!"{tenths / 10}{unit}"
      return s!"{tenths / 10}.{tenths % 10}{unit}"
    scale := scale * 1024
  return toString kib

private def swapSummary (name kind : String) (size used : Nat) (prio : String) : String :=
  let tabs := fun n : Nat => if n < 10000000 then "\t\t" else "\t"
  name ++ TextApplet.spaces (max 1 (40 - name.utf8ByteSize)) ++ kind ++
    (if kind.length < 8 then "\t\t" else "\t") ++ toString size ++ tabs size ++
    toString used ++ tabs used ++ prio

private def swapTable (opts : TextApplet.Args) (cols : List String)
    (data : List (List String)) : IO Unit := do
  let widths := data.foldl (fun widths row =>
    List.zipWith max widths (row.map String.length)) (cols.map String.length)
  for row in (if opts.has "--noheadings" then data else cols :: data) do
    let cells := List.zipWith (fun (spec : String × Nat) (value : String) =>
      let (col, width) := spec
      if opts.has "--raw" then value.replace " " "\\x20"
      else if col == "NAME" || col == "TYPE" then value ++ TextApplet.spaces (width - value.length)
      else padLeft width ' ' value) (cols.zip widths) row
    IO.println (" ".intercalate cells).trimAsciiEnd.copy

def runSwapon : Applet :=
  TextApplet.run "swapon [-s | --show[=COLUMNS] [--raw] [--bytes] [--noheadings]] [--sysroot DIR]"
    fun args => do
      let opts ← TextApplet.parse args ["-s", "--summary", "--show", "--raw", "--bytes",
        "--noheadings"] ["--sysroot", "--show"]
      unless opts.operands.isEmpty do usageError
      let summary := opts.has "-s" || opts.has "--summary"
      let cols := ((opts.get "--show" "NAME,TYPE,SIZE,USED,PRIO").splitOn ",").map String.toUpper
      unless cols.all swapColumns.contains do usageError
      let root := System.FilePath.mk (opts.get "--sysroot" "/")
      let _ :: lines ← rows (root / "proc/swaps").toString | usageError
      if lines.isEmpty then return exitOk
      if summary then IO.println "Filename\t\t\t\tType\t\tSize\t\tUsed\t\tPriority"
      let mut table : List (List String) := []
      for line in lines do
        let [path, kind, sizeText, usedText, prio] := wordsOf line | usageError
        let name := (path.replace "\\040" " ").replace "\\134" "\\"
        let size ← number sizeText
        let used ← number usedText
        if summary then
          IO.println (swapSummary name kind size used prio)
        else
          let bytes := opts.has "--bytes"
          let values := [name, kind, swapSize size bytes, swapSize used bytes, prio]
          table := (cols.map fun col => values[swapColumns.idxOf col]!) :: table
      unless summary do swapTable opts cols table.reverse
      return exitOk

abbrev SwaponApplet := AppletTag "swapon" runSwapon

end Lutils
