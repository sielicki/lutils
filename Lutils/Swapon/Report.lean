-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common
import Lutils.Shared.TextArgs

namespace Lutils.Swapon

inductive Column where
  | name | kind | size | used | priority

def Column.heading : Column → String
  | .name => "NAME"
  | .kind => "TYPE"
  | .size => "SIZE"
  | .used => "USED"
  | .priority => "PRIO"

def parseColumn : String → Except String Column
  | "NAME" => .ok .name
  | "TYPE" => .ok .kind
  | "SIZE" => .ok .size
  | "USED" => .ok .used
  | "PRIO" => .ok .priority
  | _ => .error "invalid arguments (see --help)"

theorem parseColumn_heading (col : Column) : parseColumn col.heading = .ok col := by
  cases col <;> rfl

structure Query where
  root : System.FilePath
  columns : List Column
  summary : Bool
  raw : Bool
  bytes : Bool
  headings : Bool

def parseQuery (args : List String) : Except String Query := do
  let opts ← TextApplet.parseArgs args ["-s", "--summary", "--show", "--raw", "--bytes",
    "--noheadings"] ["--sysroot", "--show"]
  unless opts.operands.isEmpty do throw "invalid arguments (see --help)"
  let cols := (opts.get "--show" "NAME,TYPE,SIZE,USED,PRIO").toUpper.splitOn ","
  let columns ← cols.mapM parseColumn
  return {
    root := System.FilePath.mk (opts.get "--sysroot" "/")
    columns := columns
    summary := opts.has "-s" || opts.has "--summary"
    raw := opts.has "--raw"
    bytes := opts.has "--bytes"
    headings := !opts.has "--noheadings"
  }

structure Entry where
  name : String
  kind : String
  size : Nat
  used : Nat
  priority : String

private def parseEntry (line : String) : Except String Entry := do
  let [path, kind, size, used, priority] := wordsOf line | throw "invalid arguments (see --help)"
  let name := (path.replace "\\040" " ").replace "\\134" "\\"
  let kib ← TextApplet.parseNatural size
  let occupied ← TextApplet.parseNatural used
  return ⟨name, kind, kib, occupied, priority⟩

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

def Column.value (col : Column) (bytes : Bool) (entry : Entry) : String :=
  match col with
  | .name => entry.name
  | .kind => entry.kind
  | .size => swapSize entry.size bytes
  | .used => swapSize entry.used bytes
  | .priority => entry.priority

def Column.width (col : Column) (bytes : Bool) : List Entry → Nat
  | [] => col.heading.length
  | row :: rest => max (col.value bytes row).length (col.width bytes rest)

/-- Sizing accounts for every row, including in byte-count mode. -/
theorem Column.value_fits (col : Column) (bytes : Bool) (row : Entry)
    (rows : List Entry) (h : row ∈ rows) :
    (col.value bytes row).length ≤ col.width bytes rows := by
  induction rows with
  | nil => exact False.elim (List.not_mem_nil h)
  | cons head rest ih =>
    rw [Column.width]
    cases List.mem_cons.mp h with
    | inl same => subst row; exact Nat.le_max_left _ _
    | inr mem => exact Nat.le_trans (ih mem) (Nat.le_max_right _ _)

private def spaces (n : Nat) := String.ofList (List.replicate n ' ')

private def summaryRow (row : Entry) : String :=
  let tabs := fun n : Nat => if n < 10000000 then "\t\t" else "\t"
  row.name ++ spaces (max 1 (40 - row.name.utf8ByteSize)) ++ row.kind ++
    (if row.kind.length < 8 then "\t\t" else "\t") ++ toString row.size ++ tabs row.size ++
    toString row.used ++ tabs row.used ++ row.priority

private def table (q : Query) (rows : List Entry) : List String :=
  let layout := q.columns.map fun col => (col, if q.raw then 0 else col.width q.bytes rows)
  let render := fun (get : Column → String) =>
    let cells := layout.map fun (col, width) =>
      let text := get col
      if q.raw then text.replace " " "\\x20"
      else match col with
        | .name | .kind => text ++ spaces (width - text.length)
        | _ => padLeft width ' ' text
    (" ".intercalate cells).trimAsciiEnd.copy
  let header := if q.headings then [render Column.heading] else []
  header ++ rows.map fun row => render (fun col => col.value q.bytes row)

def report (q : Query) (input : String) : Except String String := do
  let _ :: lines := (linesOf input).1 | throw "invalid arguments (see --help)"
  if lines.isEmpty then return ""
  let rows ← lines.mapM parseEntry
  if q.summary then
    let header := "Filename\t\t\t\tType\t\tSize\t\tUsed\t\tPriority"
    return unlinesOf (header :: rows.map summaryRow) true
  return unlinesOf (table q rows) true

private def sample (args : List String) (rows : String) : Option String :=
  ((parseQuery args).bind fun q => report q ("Filename Type Size Used Priority\n" ++ rows)).toOption

#guard sample [] "" == some ""
#guard sample ["--show=PRIO,name,PRIO"] "/swap file 2 0 -1\n" ==
  some "PRIO NAME  PRIO\n  -1 /swap   -1\n"
#guard sample ["--raw", "--show=NAME,SIZE,USED"] "/a\\040b file 1536 0 -1\n" ==
  some "NAME SIZE USED\n/a\\x20b 1.5M 0B\n"
#guard sample ["--bytes", "--noheadings", "--show=SIZE"] "/s file 2 1 0" == some "2048\n"
#guard sample ["-s"] "/s file 2 1 0\n" == some
  ("Filename\t\t\t\tType\t\tSize\t\tUsed\t\tPriority\n/s" ++ spaces 38 ++ "file\t\t2\t\t1\t\t0\n")
#guard (sample ["-s"] "/s file 2 1 0\n/b file bad 0 2").isNone
#guard (parseQuery ["-a"]).toOption.isNone
#guard (parseQuery ["--show=NAME,BAD"]).toOption.isNone

end Lutils.Swapon
