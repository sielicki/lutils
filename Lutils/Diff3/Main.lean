-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

private def mergeInput (name : String) : IO (Array String) := do
  let some text := String.fromUTF8? (← readOperandBytes name)
    | throw (IO.userError "expected UTF-8 text")
  let (lines, terminated) := linesOf text
  unless text.isEmpty || terminated do throw (IO.userError "expected newline-terminated input")
  return lines.toArray

/-- Usage: diff3 (-m|--merge) [-L LABEL | --label=LABEL]... LEFT BASE RIGHT
Merge aligned lines. Up to three labels replace the operand names in conflict
markers, in left, base, right order. -/
def runDiff3 : Applet := fun prog args => do
  let usage := "diff3 (-m|--merge) [-L LABEL | --label=LABEL]... LEFT BASE RIGHT"
  try
    let opts ← TextApplet.parse args ["-m", "--merge", "--help", "--version"] ["-L", "--label"]
    if let some code ← handleMetaFlags prog usage opts.flags.reverse then return code
    unless opts.has "-m" || opts.has "--merge" do
      throw (IO.userError "expected -m or --merge")
    let [left, base, right] := opts.operands | throw (IO.userError "expected three files")
    let labels := opts.options.reverse.map Prod.snd
    if labels.length > 3 then throw (IO.userError "too many labels")
    let leftLabel := (labels[0]?).getD left
    let baseLabel := (labels[1]?).getD base
    let rightLabel := (labels[2]?).getD right
    let a ← mergeInput left
    let b ← mergeInput base
    let c ← mergeInput right
    if a == b || c == b || a == c then
      let chosen := if a == b then c else a
      for line in chosen do IO.println line
      return exitOk
    unless a.size == b.size && b.size == c.size do
      throw (IO.userError "simultaneous insertions and deletions are unsupported")
    let mut conflict := false
    for i in [:a.size] do
      if a[i]! == b[i]! then IO.println c[i]!
      else if c[i]! == b[i]! || a[i]! == c[i]! then IO.println a[i]!
      else
        IO.println s!"<<<<<<< {leftLabel}"
        IO.println a[i]!
        IO.println s!"||||||| {baseLabel}"
        IO.println b[i]!
        IO.println "======="
        IO.println c[i]!
        IO.println s!">>>>>>> {rightLabel}"
        conflict := true
    return if conflict then exitFail else exitOk
  catch e =>
    reportError prog (describeError e)
    return exitUsage

/-- Standalone entry point for `diff3`. -/
abbrev Diff3Applet := AppletTag "diff3" runDiff3

end Lutils
