/- sdiff utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

def runSdiff : Applet := fun prog args => do
  try
    let opts ← TextApplet.parse args ["-s", "--suppress-common-lines"] ["-w", "--width"]
    let [a, b] := opts.operands | throw (IO.userError "expected two files")
    let width ← TextApplet.width opts "130"
    if width < 5 then throw (IO.userError "width too small")
    let (left, leftNl) := linesOf (← readOperandText a)
    let (right, rightNl) := linesOf (← readOperandText b)
    let xs := left.toArray
    let ys := right.toArray
    let half := (width - 3) / 2
    let mut different := false
    for i in [:max xs.size ys.size] do
      let x := xs[i]?
      let y := ys[i]?
      let same := x == y && (i + 1 < xs.size || leftNl) == (i + 1 < ys.size || rightNl)
      if same && (opts.has "-s" || opts.has "--suppress-common-lines") then continue
      if !same then different := true
      let marker := if same then " " else if x.isNone then ">" else if y.isNone then "<" else "|"
      let lhs := ((x.getD "").take half).copy
      let rhs := ((y.getD "").take half).copy
      let row := lhs ++ TextApplet.spaces (half + 1 - lhs.length) ++ marker ++ " " ++ rhs
      putStr (row.trimAsciiEnd.copy ++ "\n")
    return if different then exitFail else exitOk
  catch e =>
    reportError prog (describeError e)
    return exitUsage

/-- Multicall registration for `sdiff`. -/
abbrev SdiffApplet := AppletTag "sdiff" runSdiff

end Lutils
