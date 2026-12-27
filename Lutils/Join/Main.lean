-- SPDX-License-Identifier: Apache-2.0
/- join utility implementation. -/
import Lutils.Shared.TextApplet
import Std.Data.HashMap

namespace Lutils

private def joinFields (line : String) (separator : String) (field : Nat) :
    String × List String :=
  let fields := if separator.isEmpty then wordsOf line else line.splitOn separator
  ((fields[field - 1]?).getD "", fields.take (field - 1) ++ fields.drop field)

def runJoin : Applet := TextApplet.run "join [-t SEP] [-1 N] [-2 N] FILE1 FILE2" fun args => do
  let opts ← TextApplet.parse args [] ["-t", "-1", "-2", "-j"]
  let [first, second] := opts.operands | throw (IO.userError "expected two input files")
  if first == "-" && second == "-" then throw (IO.userError "both files are standard input")
  let sep := opts.get "-t" ""
  let delim := if sep.isEmpty then " " else sep
  let one ← TextApplet.natural (opts.get "-1" (opts.get "-j" "1"))
  let two ← TextApplet.natural (opts.get "-2" (opts.get "-j" "1"))
  if one == 0 || two == 0 then throw (IO.userError "fields start at 1")
  let left := (linesOf (← readOperandText first)).1
  let right := (linesOf (← readOperandText second)).1
  let mut index : Std.HashMap String (List (List String)) := {}
  for line in right.reverse do
    let (key, row) := joinFields line sep two
    index := index.insert key (row :: index.getD key [])
  for line in left do
    let (key, row) := joinFields line sep one
    for other in index.getD key [] do
      putStr (delim.intercalate (key :: (row ++ other)) ++ "\n")
  return exitOk

/-- Standalone entry point for `join`. -/
abbrev JoinApplet := AppletTag "join" runJoin

end Lutils
