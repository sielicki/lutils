-- SPDX-License-Identifier: Apache-2.0
/- Usage: sdiff [-l|--left-column] [-s|--suppress-common-lines] [-w WIDTH|--width=WIDTH] FILE1 FILE2
Compare corresponding lines. For common lines, -l shows only the left entry
with a ( marker and -s omits the row entirely. -/
import Lutils.Shared.TextApplet
import Lutils.Shared.UnicodeWidth

namespace Lutils

private def sdiffPadding (start stop : Nat) (useTabs : Bool) : String :=
  let tabs := if useTabs then stop / 8 - start / 8 else 0
  if tabs == 0 then TextApplet.spaces (stop - start)
  else String.ofList (List.replicate tabs '\t') ++ TextApplet.spaces (stop % 8)

/-- Clip by display columns and return the column where padding starts. -/
private def sdiffField (line : String) (limit : Nat) : String × Nat := Id.run do
  let mut text := ""
  let mut col := 0
  for c in line.toList do
    let next := if c == '\t' then (col / 8 + 1) * 8 else col + unicodeScalarCells c.toNat
    if next > limit || (c == '\t' && next == limit) then break
    col := next
    text := text.push c
  return (text, col)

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
    -- Round the right column to the nearest tab stop while reserving a
    -- three-cell gutter. Keep the compact space layout at the first stop.
    let aligned := (width + 3 + 8) / 16 * 8
    let useTabs := decide (aligned > 8)
    let half := if useTabs then min (aligned - 3) (width - aligned) else (width - 3) / 2
    let rightCol := if useTabs then aligned else half + 3
    let markerCol := (half + rightCol - 1) / 2
    let mut different := false
    for i in [:max xs.size ys.size] do
      let x := xs[i]?
      let y := ys[i]?
      let xNl := x.isSome && (i + 1 < xs.size || leftNl)
      let yNl := y.isSome && (i + 1 < ys.size || rightNl)
      let same := x == y && xNl == yNl
      if same && suppress then continue
      if !same then different := true
      let (lhs, col) := sdiffField (x.getD "") half
      let mut row := lhs
      let mut pos := col
      if !same || leftColumn then
        let marker :=
          if same then "("
          else if x.isNone then ">"
          else if y.isNone then "<"
          else if xNl == yNl then "|"
          else if xNl then "/" else "\\"
        row := row ++ sdiffPadding pos markerCol useTabs ++ marker
        pos := markerCol + 1
      let rhs := y.getD ""
      if !(same && leftColumn) && !rhs.isEmpty then
        row := row ++ sdiffPadding pos rightCol useTabs ++ (sdiffField rhs half).1
      putStr (row ++ if xNl || yNl then "\n" else "")
    return if different then exitFail else exitOk
  catch e =>
    reportError prog (describeError e)
    return exitUsage

/-- Standalone entry point for `sdiff`. -/
abbrev SdiffApplet := AppletTag "sdiff" runSdiff

end Lutils
