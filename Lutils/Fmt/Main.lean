-- SPDX-License-Identifier: Apache-2.0
/- fmt utility implementation. -/
import Lutils.Fmt.Paragraph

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

namespace Fmt

-- Expand short flags only up to an option that consumes the remaining text.
private def expandFlags (args : List String) : List String := Id.run do
  let mut result := #[]
  let mut value := false
  let mut positional := false
  for arg in args do
    if value || positional then
      result := result.push arg
      value := false
      continue
    let mut tail := arg
    if arg.startsWith "-" && !arg.startsWith "--" && arg != "-" then
      let (flags, rest) := arg.toList.tail.span (fun c => "cstu".contains c)
      for c in flags do result := result.push ("-".push c)
      if rest.isEmpty then continue
      tail := "-" ++ String.ofList rest
    result := result.push tail
    positional := tail == "--"
    value := ["-p", "--prefix", "-w", "--width"].contains tail
  return result.toList

def parse (args : List String) : Except String (Options × Nat × List String) := do
  let opts ← TextApplet.parseArgs (expandFlags args)
    ["-c", "--crown-margin", "-t", "--tagged-paragraph", "-s", "--split-only",
     "-u", "--uniform-spacing"] ["-w", "--width", "-p", "--prefix"]
  let width ← TextApplet.parseWidth opts "75"
  let margin := if opts.has "-s" || opts.has "--split-only" then Margin.split
    else if opts.has "-c" || opts.has "--crown-margin" then .crown
    else if opts.has "-t" || opts.has "--tagged-paragraph" then .tagged
    else .fill
  let uniform := opts.has "-u" || opts.has "--uniform-spacing"
  let marker := opts.get "-p" (opts.get "--prefix" "")
  return (⟨margin, uniform, marker⟩, width, opts.operands)

#guard (parse ["-suw12", "-p", "-cu", "--", "-t"]).toOption.any fun (opts, width, files) =>
  opts.margin == .split && opts.uniform && width == 12 && opts.marker == "-cu" && files == ["-t"]
#guard (parse ["--prefix"]).toOption.isNone

end Fmt

def runFmt : Applet := TextApplet.run "fmt [-cstu] [-p PREFIX] [-w WIDTH] [FILE]..." fun args => do
  let (opts, width, files) ← IO.ofExcept (Fmt.parse args)
  for file in operandsOrStdin files do
    let text ← readOperandText file
    if opts.margin == .fill && !opts.uniform && opts.marker.isEmpty then
      putStr (formatText text width)
    else putStr (Fmt.formatParagraphs opts width text)
  return exitOk

/-- Standalone entry point for `fmt`. -/
abbrev FmtApplet := AppletTag "fmt" runFmt

end Lutils
