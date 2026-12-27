-- SPDX-License-Identifier: Apache-2.0
/- Usage: sdiff [-l|--left-column] [-s|--suppress-common-lines] [-w WIDTH|--width=WIDTH] FILE1 FILE2
Compare corresponding lines. For common lines, -l shows only the left entry
with a ( marker and -s omits the row entirely. -/
import Lutils.Shared.SideBySide

namespace Lutils

def runSdiff : Applet := fun prog args => do
  try
    let opts ← TextApplet.parse args
      ["-l", "--left-column", "-s", "--suppress-common-lines"] ["-w", "--width"]
    let leftColumn := opts.has "-l" || opts.has "--left-column"
    let suppress := opts.has "-s" || opts.has "--suppress-common-lines"
    let [a, b] := opts.operands | throw (IO.userError "expected two files")
    let width ← TextApplet.width opts "130"
    if width < 5 then throw (IO.userError "width too small")
    let (left, leftNl) := linesOf (← readOperandText a)
    let (right, rightNl) := linesOf (← readOperandText b)
    let xs := left.toArray
    let ys := right.toArray
    let layout := SideBySide.layout width
    let mut different := false
    for i in [:max xs.size ys.size] do
      let x := xs[i]?
      let y := ys[i]?
      let xNl := x.isSome && (i + 1 < xs.size || leftNl)
      let yNl := y.isSome && (i + 1 < ys.size || rightNl)
      let same := x == y && xNl == yNl
      if same && suppress then continue
      if !same then different := true
      putStr (layout.row x y xNl yNl same leftColumn)
    return if different then exitFail else exitOk
  catch e =>
    reportError prog (describeError e)
    return exitUsage

/-- Standalone entry point for `sdiff`. -/
abbrev SdiffApplet := AppletTag "sdiff" runSdiff

end Lutils
