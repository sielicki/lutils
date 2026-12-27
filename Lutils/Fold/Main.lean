-- SPDX-License-Identifier: Apache-2.0
/- fold utility implementation. -/
import Lutils.Shared.TextApplet
import Lutils.Shared.UnicodeWidth

namespace Lutils

private def foldColumn (column : Nat) (c : Char) : Nat :=
  match c with
  | '\t' => (column / 8 + 1) * 8
  | '\r' => 0
  | '\x08' => column - 1
  | _ => column + unicodeScalarCells c.toNat

private def foldColumnStep (width : Nat) (s : String × Nat) (c : Char) : String × Nat :=
  if c = '\n' then (s.1.push c, 0)
  else
    let next := foldColumn s.2 c
    if 0 < s.2 ∧ width < next then ((s.1.push '\n').push c, foldColumn 0 c)
    else (s.1.push c, next)

private def scanColumns (text : String) (width : Nat) : String × Nat :=
  text.foldl (foldColumnStep width) ("", 0)

/-- Fold at display columns, allowing a single tab or wide character to exceed the width. -/
def foldColumns (text : String) (width : Nat) : String :=
  (scanColumns text width).1

private theorem scanColumns_push (text : String) (width : Nat) (c : Char) :
    scanColumns (text.push c) width = foldColumnStep width (scanColumns text width) c := by
  simp [scanColumns]

/-- Folding preserves every non-newline character in order. -/
theorem foldColumns_preserves_content (text : String) (width : Nat) :
    (foldColumns text width).toList.filter (· != '\n') = text.toList.filter (· != '\n') := by
  unfold foldColumns
  induction text using String.push_induction with
  | empty => simp [scanColumns]
  | push t c ih =>
    rw [scanColumns_push]
    unfold foldColumnStep
    split
    · simp [ih]
    · split <;> simp [ih]

/-- A second pass at the same width leaves every line break in place. -/
theorem foldColumns_idempotent (text : String) (width : Nat) :
    foldColumns (foldColumns text width) width = foldColumns text width := by
  -- Replaying the output also reproduces its final column.
  have replay : scanColumns (scanColumns text width).1 width = scanColumns text width := by
    induction text using String.push_induction with
    | empty => simp [scanColumns]
    | push t c ih =>
      rw [scanColumns_push]
      by_cases newline : c = '\n'
      · subst c
        simp [foldColumnStep, scanColumns_push, ih]
      by_cases wrap : 0 < (scanColumns t width).2 ∧ width < foldColumn (scanColumns t width).2 c <;>
        simp [foldColumnStep, scanColumns_push, ih, newline, wrap]
  exact congrArg Prod.fst replay

#guard foldColumns "ab\n\ncde" 2 == "ab\n\ncd\ne"
#guard foldColumns "a\tb" 4 == "a\n\t\nb"
#guard foldColumns "ab\x08c\rd" 2 == "ab\x08c\rd"
#guard foldColumns "e\u0301界x" 3 == "e\u0301界\nx"

private def foldBytes (data : ByteArray) (width : Nat) : ByteArray := Id.run do
  let mut output := ByteArray.empty
  let mut column := 0
  for byte in data do
    if byte == 10 then
      column := 0
    else
      if column == width then
        output := output.push 10
        column := 0
      column := column + 1
    output := output.push byte
  return output

def runFold : Applet := TextApplet.run "fold [-b] [-w WIDTH] [FILE]..." fun args => do
  let opts ← TextApplet.parse args ["-b", "--bytes"] ["-w", "--width"]
  let width ← TextApplet.width opts "80"
  for file in operandsOrStdin opts.operands do
    if opts.has "-b" || opts.has "--bytes" then
      writeStdout (foldBytes (← readOperandBytes file) width)
    else
      putStr (foldColumns (← readOperandText file) width)
  return exitOk

/-- Standalone entry point for `fold`. -/
abbrev FoldApplet := AppletTag "fold" runFold

end Lutils
