-- SPDX-License-Identifier: Apache-2.0
/- fmt utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

/-- Track the current line's character count as words are appended. -/
private structure FmtLayout where
  output : String := ""
  column : Nat := 0

namespace FmtLayout

private def finish (s : FmtLayout) : String :=
  if s.column = 0 then s.output else s.output.push '\n'

private def addWord (width : Nat) (s : FmtLayout) (word : String) : FmtLayout :=
  let len := word.length
  let next := s.column + 1 + len
  if 0 < s.column ∧ next ≤ width then
    ⟨s.output.push ' ' ++ word, next⟩
  else
    ⟨s.finish ++ word, len⟩

/-- Only an oversized word can overflow a line, and it starts on its own line. -/
private theorem addWord_overflow (width : Nat) (s : FmtLayout) (word : String) :
    let next := addWord width s word
    (width < next.column ↔ width < word.length) ∧
      (width < word.length → next.output = s.finish ++ word) := by
  simp only [addWord]
  split
  · have lineFits : ¬ width < s.column + 1 + word.length := by omega
    have wordFits : ¬ width < word.length := by omega
    simp [lineFits, wordFits]
  · simp

private def addLine (width : Nat) (s : FmtLayout) (line : String) : FmtLayout :=
  match wordsOf line with
  | [] => ⟨s.finish.push '\n', 0⟩
  | words => words.foldl (addWord width) s

end FmtLayout

private def formatText (text : String) (width : Nat) : String :=
  ((linesOf text).1.foldl (FmtLayout.addLine width) {}).finish

#guard formatText "" 5 == ""
#guard formatText "one\ntwo three\n" 7 == "one two\nthree\n"
#guard formatText "é\t猫 x" 3 == "é 猫\nx\n"
#guard formatText "a longer b" 3 == "a\nlonger\nb\n"
#guard formatText "\na\n \t\n\nb\n\n" 8 == "\na\n\n\nb\n\n"

def runFmt : Applet := TextApplet.run "fmt [-w WIDTH] [FILE]..." fun args => do
  let opts ← TextApplet.parse args [] ["-w", "--width"]
  let width ← TextApplet.width opts "75"
  for file in operandsOrStdin opts.operands do
    putStr (formatText (← readOperandText file) width)
  return exitOk

/-- Standalone entry point for `fmt`. -/
abbrev FmtApplet := AppletTag "fmt" runFmt

end Lutils
