-- SPDX-License-Identifier: Apache-2.0
/- ptx utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

/-- Take whole words nearest the keyword first. The right field always includes
the keyword, even when it alone exceeds the available space. -/
private def ptxField (words : List String) (room : Nat) (isLeft : Bool) : String := Id.run do
  let mut kept : List String := []
  let mut used := 0
  for word in words do
    if used + word.length > room && (isLeft || !kept.isEmpty) then
      return if isLeft then "/" ++ " ".intercalate kept else " ".intercalate kept.reverse ++ "/"
    kept := word :: kept
    used := used + word.length + 1
  return " ".intercalate (if isLeft then kept else kept.reverse)

/-- Emit each word in its original line context, sorted by keyword. -/
def runPtx : Applet := TextApplet.run "ptx [-f] [-w WIDTH] [FILE]..." fun args => do
  let opts ← TextApplet.parse args ["-f"] ["-w"]
  let width ← TextApplet.width opts "72"
  -- GNU emits a leading gap even without reference text, and reserves two
  -- columns in each half for possible truncation marks.
  let half := width / 2
  let leftWidth := half - 3
  let mut entries : List (String × String) := []
  for line in (linesOf (← TextApplet.readText opts.operands)).1 do
    let words := wordsOf line
    for (word, i) in words.zipIdx do
      let before := (words.take i).reverse
      let left := ptxField before (leftWidth - 2) true
      -- When no preceding word fits, the marker follows the entire blank field.
      let padding := if (before.headD "").length > leftWidth - 2 then leftWidth + 1 else leftWidth
      let right := ptxField (words.drop i) (half - 2) false
      let context := "   " ++ padLeft padding ' ' left ++ "   " ++ right
      let key := if opts.has "-f" then word.toLower else word
      entries := (key, context) :: entries
  for entry in entries.reverse.mergeSort (fun a b => a.1 ≤ b.1) do
    putStr (entry.2 ++ "\n")
  return exitOk

/-- Standalone entry point for `ptx`. -/
abbrev PtxApplet := AppletTag "ptx" runPtx

end Lutils
