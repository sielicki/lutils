-- SPDX-License-Identifier: Apache-2.0
/- join utility implementation. -/
import Lutils.Shared.TextApplet
import Std.Data.HashMap

namespace Lutils

namespace Join

private structure Options where
  first : String
  second : String
  sep : String
  leftField : Nat
  rightField : Nat

private def parse (args : List String) : Except String Options := do
  let opts ← TextApplet.parseArgs args [] ["-t", "-1", "-2", "-j"]
  let [first, second] := opts.operands | throw "expected two input files"
  if first == "-" && second == "-" then throw "both files are standard input"
  let common := opts.get "-j" "1"
  let one ← TextApplet.parseNatural (opts.get "-1" common)
  let two ← TextApplet.parseNatural (opts.get "-2" common)
  if one == 0 || two == 0 then throw "fields start at 1"
  return ⟨first, second, opts.get "-t" "", one, two⟩

/-- Select a one-based key. A missing column leaves all fields in the row. -/
def selectField (fields : List String) (field : Nat) : String × List String :=
  let (before, rest) := fields.splitAt (field - 1)
  (rest.headD "", before ++ rest.tail)

theorem selectField_at (before after : List String) (key : String) :
    selectField (before ++ key :: after) (before.length + 1) = (key, before ++ after) := by
  simp [selectField]

def fields (sep : String) (field : Nat) (line : String) : String × List String :=
  selectField (if sep.isEmpty then wordsOf line else line.splitOn sep) field

def indexRight (sep : String) (field : Nat) (lines : List String) :
    Std.HashMap String (List (List String)) :=
  lines.foldr (fun line index =>
    let entry := fields sep field line
    index.insert entry.1 (entry.2 :: index.getD entry.1 [])) {}

/-- Looking up a key yields exactly the matching rows, including duplicates in input order. -/
theorem indexRight_getD (sep : String) (field : Nat) (lines : List String) (key : String) :
    (indexRight sep field lines).getD key [] = lines.filterMap (fun line =>
      let entry := fields sep field line
      if entry.1 = key then some entry.2 else none) := by
  unfold indexRight
  induction lines with
  | nil => simp
  | cons line rest ih =>
    simp only [List.foldr_cons, Std.HashMap.getD_insert, beq_iff_eq, List.filterMap_cons]
    by_cases h : (fields sep field line).1 = key <;> simp [h, ih]

private def render (delim key : String) (left right : List String) : String :=
  delim.intercalate (key :: (left ++ right)) ++ "\n"

#guard (parse ["-j2", "-13", "a", "b"]).toOption.map (fun o => (o.leftField, o.rightField)) ==
  some (3, 2)
#guard (parse ["-j0", "a", "b"]).toOption.isNone
#guard (parse ["-", "-"]).toOption.isNone
#guard fields "" 2 "  a\t key  b " == ("key", ["a", "b"])
#guard fields ":" 3 "only:two" == ("", ["only", "two"])
#guard (indexRight ":" 2 ["a:k", "x:q", "b:k", "a:k"]).getD "k" [] == [["a"], ["b"], ["a"]]
#guard render ":" "k" ["", "left"] ["right", ""] == "k::left:right:\n"

end Join

def runJoin : Applet := TextApplet.run "join [-t SEP] [-1 N] [-2 N] FILE1 FILE2" fun args => do
  let opts ← IO.ofExcept (Join.parse args)
  let left := (linesOf (← readOperandText opts.first)).1
  let right := (linesOf (← readOperandText opts.second)).1
  let index := Join.indexRight opts.sep opts.rightField right
  let delim := if opts.sep.isEmpty then " " else opts.sep
  for line in left do
    let (key, row) := Join.fields opts.sep opts.leftField line
    for other in index.getD key [] do
      putStr (Join.render delim key row other)
  return exitOk

/-- Standalone entry point for `join`. -/
abbrev JoinApplet := AppletTag "join" runJoin

end Lutils
