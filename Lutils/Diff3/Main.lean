import Lutils.Shared.Common

namespace Lutils


private def mergeInput (name : String) : IO (Array String) := do
  let some text := String.fromUTF8? (← readOperandBytes name)
    | throw (IO.userError "expected UTF-8 text")
  let (lines, terminated) := linesOf text
  unless text.isEmpty || terminated do throw (IO.userError "expected newline-terminated input")
  return lines.toArray

/-- Three-way merge of aligned lines. Conflicts include the common ancestor. -/
def runDiff3 : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "diff3 -m LEFT BASE RIGHT" args then return code
  let ["-m", left, base, right] := args | do
    reportError prog "expected -m LEFT BASE RIGHT"
    return exitUsage
  try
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
        IO.println s!"<<<<<<< {left}"
        IO.println a[i]!
        IO.println s!"||||||| {base}"
        IO.println b[i]!
        IO.println "======="
        IO.println c[i]!
        IO.println s!">>>>>>> {right}"
        conflict := true
    return if conflict then exitFail else exitOk
  catch e =>
    reportError prog (describeError e)
    return exitUsage

/-- Multicall registration for `diff3`. -/
abbrev Diff3Applet := AppletTag "diff3" runDiff3

end Lutils
