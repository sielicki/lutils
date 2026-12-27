-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet
import Lutils.Shared.UnicodeWidth

namespace Lutils.SideBySide

private def padding (start stop : Nat) (useTabs : Bool) : String :=
  let tabs := if useTabs then stop / 8 - start / 8 else 0
  if tabs == 0 then TextApplet.spaces (stop - start)
  else String.ofList (List.replicate tabs '\t') ++ TextApplet.spaces (stop % 8)

/-- Clip by display columns and return the column where padding starts. -/
private def field (line : String) (limit : Nat) : String × Nat := Id.run do
  let mut text := ""
  let mut col := 0
  for c in line.toList do
    let next := if c == '\t' then (col / 8 + 1) * 8 else col + unicodeScalarCells c.toNat
    if next > limit || (c == '\t' && next == limit) then break
    col := next
    text := text.push c
  return (text, col)

structure Layout where
  half : Nat
  right : Nat
  marker : Nat
  tabs : Bool

/-- Round the right column to a tab stop, leaving a gutter between columns. -/
def layout (width : Nat) : Layout :=
  let aligned := (width + 11) / 16 * 8
  let tabs := decide (aligned > 8)
  let half := if tabs then min (aligned - 3) (width - aligned) else (width - 3) / 2
  let right := if tabs then aligned else half + 3
  ⟨half, right, (half + right - 1) / 2, tabs⟩

/-- Both fields fit the selected width, with the marker strictly between them. -/
theorem layout_fits (width : Nat) (h : 5 ≤ width) :
    let l := layout width
    l.half < l.marker ∧ l.marker < l.right ∧ l.right + l.half ≤ width := by
  by_cases htab : (width + 11) / 16 * 8 > 8 <;> simp [layout, htab] <;> omega

/-- Text excludes its line ending. An absent field is distinct from a blank line. -/
def Layout.row (l : Layout) (x y : Option String) (xNl yNl same leftColumn : Bool) : String := Id.run do
  let (lhs, col) := field (x.getD "") l.half
  let mut row := lhs
  let mut pos := col
  if !same || leftColumn || x.isNone || y.isNone then
    let mark :=
      if same then (if x.isNone then ")" else "(")
      else if x.isNone then ">"
      else if y.isNone then "<"
      else if xNl == yNl then "|"
      else if xNl then "/" else "\\"
    row := row ++ padding pos l.marker l.tabs ++ mark
    pos := l.marker + 1
  let rhs := y.getD ""
  if !(same && leftColumn) && !rhs.isEmpty then
    row := row ++ padding pos l.right l.tabs ++ (field rhs l.half).1
  return row ++ if xNl || yNl then "\n" else ""

#guard (layout 13).row (some "longer") (some "last") true true false false == "longe | last\n"
#guard (layout 13).row (some "same") (some "same") true true true true == "same  (\n"

end Lutils.SideBySide
