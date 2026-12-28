-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TabStops
import Lutils.Shared.TextApplet
import Lutils.Shared.UnicodeWidth

namespace Lutils.SideBySide

private def padding (start stop : Nat) (useTabs : Bool) : String :=
  let period := TabWidth.eight.value
  let tabs := if useTabs then stop / period - start / period else 0
  if tabs == 0 then TextApplet.spaces (stop - start)
  else String.ofList (List.replicate tabs '\t') ++ TextApplet.spaces (stop % period)

/-- Clip by display columns and return the column where padding starts. -/
private def field (line : String) (limit : Nat) : String × Nat := Id.run do
  let mut text := ""
  let mut col := 0
  for c in line.toList do
    let next := if c == '\t' then TabWidth.eight.next col else col + unicodeScalarCells c.toNat
    if next > limit || (c == '\t' && next == limit) then break
    col := next
    text := text.push c
  return (text, col)

structure Layout where
  half : Nat
  right : Nat
  marker : Nat
  tabs : Bool

/-- Reserve one marker cell with a space on either side. -/
private def gutterWidth : Nat := 3

/-- With equal fields the right field starts at (width + gutterWidth) / 2.
Round to the nearest tab stop, breaking ties to the right. In doubled
coordinates the rounding bias is one full tab period. -/
private def alignedRight (width : Nat) : Nat :=
  let period := TabWidth.eight.value
  (width + gutterWidth + period) / (2 * period) * period

/-- Use spaces alone if the right field would start at or before the first tab stop. -/
def layout (width : Nat) : Layout :=
  let aligned := alignedRight width
  let tabs := decide (aligned > TabWidth.eight.value)
  let half := if tabs then min (aligned - gutterWidth) (width - aligned) else (width - gutterWidth) / 2
  let right := if tabs then aligned else half + gutterWidth
  ⟨half, right, (half + right - 1) / 2, tabs⟩

theorem layout_tab_aligned (width : Nat) (h : (layout width).tabs = true) :
    TabWidth.eight.value ∣ (layout width).right := by
  simp only [layout] at h ⊢
  rw [h]
  unfold alignedRight
  exact Nat.dvd_mul_left _ _

/-- Both fields fit the selected width, with the marker strictly between them. -/
theorem layout_fits (width : Nat) (h : 5 ≤ width) :
    let l := layout width
    l.half < l.marker ∧ l.marker < l.right ∧ l.right + l.half ≤ width := by
  by_cases htab : alignedRight width > TabWidth.eight.value <;> simp [layout, htab] <;>
    simp [alignedRight, gutterWidth, TabWidth.eight] at * <;> omega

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
#guard !(layout 20).tabs && (layout 20).right == 11
#guard (layout 21).row (some "a") (some "b") true true false false == "a\t  |\tb\n"
#guard field "x\ty" 8 == ("x", 1) && field "x\ty" 9 == ("x\ty", 9)

end Lutils.SideBySide
