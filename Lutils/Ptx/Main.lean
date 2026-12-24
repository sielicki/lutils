/- ptx utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

/-- Emit each word in its original line context, sorted by keyword. -/
def runPtx : Applet := TextApplet.run "ptx [-f] [-w WIDTH] [FILE]..." fun args => do
  let opts ← TextApplet.parse args ["-f"] ["-w"]
  let width ← TextApplet.width opts "72"
  let mut entries : List (String × String) := []
  for line in (linesOf (← TextApplet.readText opts.operands)).1 do
    let words := wordsOf line
    for (word, i) in words.zipIdx do
      let left := " ".intercalate (words.take i)
      let right := " ".intercalate (words.drop i)
      let half := (width - 3) / 2
      let context := padLeft half ' ' (left.takeEnd half).copy ++ "   " ++
        (right.take (width - half - 3)).copy
      let key := if opts.has "-f" then word.toLower else word
      entries := (key, context) :: entries
  for entry in entries.reverse.mergeSort (fun a b => a.1 ≤ b.1) do
    putStr (entry.2 ++ "\n")
  return exitOk

/-- Multicall registration for `ptx`. -/
abbrev PtxApplet := AppletTag "ptx" runPtx

end Lutils
