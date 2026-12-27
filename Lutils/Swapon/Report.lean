-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli
import Lutils.Shared.Linux
import Lutils.Shared.TextApplet

namespace Lutils.Swapon

open TextApplet (spaces)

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

open scoped TextApplet in
def parseQuery (args : List String) : Except String Query := do
  let opts ← cli% args ["-s", "--summary", "--show" : optional, "--raw",
    "--bytes", "--noheadings", "--sysroot" : required]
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
  let kib ← Linux.parseNumber size
  let occupied ← Linux.parseNumber used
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

/-- Summary rows print independently. A table needs all entries to compute its widths. -/
def report (q : Query) (input : String) : List (Except String String) :=
  match (linesOf input).1 with
  | [] => [.error "invalid arguments (see --help)"]
  | [_] => []
  | _ :: lines =>
    if q.summary then
      let header := "Filename\t\t\t\tType\t\tSize\t\tUsed\t\tPriority"
      .ok header :: lines.map fun line => summaryRow <$> parseEntry line
    else
      match lines.mapM parseEntry with
      | .ok rows => (table q rows).map Except.ok
      | .error message => [.error message]

private def sample (args : List String) (rows : String) : List (Option String) :=
  match parseQuery args with
  | .ok q => (report q ("Filename Type Size Used Priority\n" ++ rows)).map Except.toOption
  | .error _ => [none]

#guard sample [] "" == []
#guard sample ["--show=PRIO,name,PRIO"] "/swap file 2 0 -1\n" ==
  [some "PRIO NAME  PRIO", some "  -1 /swap   -1"]
#guard sample ["--raw", "--show=NAME,SIZE,USED"] "/a\\040b file 1536 0 -1\n" ==
  [some "NAME SIZE USED", some "/a\\x20b 1.5M 0B"]
#guard sample ["--bytes", "--noheadings", "--show=SIZE"] "/s file 2 1 0" == [some "2048"]
#guard sample ["-s"] "/s file 2 1 0\n/b file bad 0 2" ==
  [some "Filename\t\t\t\tType\t\tSize\t\tUsed\t\tPriority",
   some ("/s" ++ spaces 38 ++ "file\t\t2\t\t1\t\t0"), none]
#guard sample ["--show"] "/s file 2 1 0\n/b file bad 0 2" == [none]
#guard (parseQuery ["-a"]).toOption.isNone
#guard (parseQuery ["--show=NAME,BAD"]).toOption.isNone

end Lutils.Swapon
