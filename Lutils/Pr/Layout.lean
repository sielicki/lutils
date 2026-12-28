-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ascii
import Lutils.Shared.TabStops
import Lutils.Shared.TextApplet

namespace Lutils.Pr

open TextApplet (parseDimension)

structure Options where
  columns : Nat := 1
  across : Bool := false
  width : Option Nat := none
  separator : Option String := none
  margin : Nat := 0
  height : Nat := 66
  title : Option String := none
  omitHeader : Bool := false
  omitPagination : Bool := false
  doubleSpace : Bool := false
  formFeed : Bool := false
  numbered : Bool := false
  files : List String := []

private def defaultPageWidth : Nat := 72
private def lineNumberWidth : Nat := 5

-- The header includes the title. The footer is blank.
private def headerLines : Nat := 5
def footerLines : Nat := 5
private def reservedLines : Nat := headerLines + footerLines

def Options.headers (o : Options) : Bool := !o.omitHeader && o.height > reservedLines

private def Options.lineSpacing (o : Options) : Nat := if o.doubleSpace then 2 else 1

def Options.rows (o : Options) : Nat :=
  let body := if o.headers then o.height - reservedLines else o.height
  if o.doubleSpace then max 1 (body / o.lineSpacing) else body

def Options.pageCapacity (o : Options) : Nat := o.rows * o.columns

def Options.footerBlanks (o : Options) (printedRows : Nat) : Nat :=
  (o.rows - printedRows) * o.lineSpacing + footerLines

/-- In double-spaced output a full page always gets a final spacer. Without
headers, a short page gets one only for a complete, newline-terminated
input row. Down-column layout balances a short page after reading it. -/
def Options.spaceAfterLastRow (o : Options) (lines : Nat) (terminated : Bool) : Bool :=
  o.headers || lines == o.pageCapacity ||
    (terminated && (o.columns == 1 || o.across) && lines % o.columns == 0)

#guard
  let o : Options := { omitHeader := true, doubleSpace := true, columns := 2, across := true }
  o.spaceAfterLastRow 4 true && !o.spaceAfterLastRow 4 false && !o.spaceAfterLastRow 3 true
#guard
  let o : Options := { height := 8, doubleSpace := true, columns := 2 }
  !o.spaceAfterLastRow 4 true && o.spaceAfterLastRow 8 false

/-- A bare -s joins full lines with a tab. An explicit -w restores fixed
columns and changes the default -s separator to the empty string. -/
private def Options.joinLines (o : Options) : Bool :=
  o.separator.isSome && o.width.isNone

private def Options.divider (o : Options) : String :=
  match o.separator with
  | none => " "
  | some "" => if o.joinLines then "\t" else ""
  | some "\t" => if o.joinLines then "\t" else " "
  | some s => s

private def Options.columnWidth (o : Options) : Nat :=
  (o.width.getD defaultPageWidth - (o.columns - 1) * o.divider.utf8ByteSize) / o.columns

/-- Numeric short options name the column count. Only -s takes an optional
attached separator, so it must never consume the next file operand. -/
def parse (args : List String) : Except String Options := do
  let mut opts : Options := {}
  let mut remaining := args
  repeat
    let arg :: rest := remaining | break
    remaining := rest
    if arg == "--" then break
    if arg == "-" || !arg.startsWith "-" then
      opts := { opts with files := arg :: opts.files }
      continue
    let mut chars := arg.toList.tail
    repeat
      let c :: more := chars | break
      chars := more
      if c.isDigit then
        let (digits, tail) := more.span Char.isDigit
        let columns ← parseDimension (String.ofList (c :: digits)) "invalid number of columns"
        opts := { opts with columns }
        chars := tail
        continue
      match c with
      | 'a' => opts := { opts with across := true }
      | 't' | 'T' => opts := { opts with omitHeader := true, omitPagination := c == 'T' }
      | 'd' => opts := { opts with doubleSpace := true }
      | 'n' => opts := { opts with numbered := true }
      | 'f' | 'F' => opts := { opts with formFeed := true }
      | 's' =>
        opts := { opts with separator := some (String.ofList more) }
        break
      | 'w' | 'o' | 'l' | 'h' =>
        let mut value := String.ofList more
        if more.isEmpty then
          let v :: tail := remaining | throw s!"missing value for -{c}"
          remaining := tail
          value := v
        match c with
        | 'w' => opts := { opts with width := some (← parseDimension value "invalid page width") }
        | 'o' => opts := { opts with margin := ← parseDimension value "invalid margin" 0 }
        | 'l' => opts := { opts with height := ← parseDimension value "invalid page length" }
        | _ => opts := { opts with title := some value }
        break
      | _ => throw s!"unsupported option: '{arg}'"
  if opts.columnWidth == 0 then throw "page width too narrow"
  return { opts with files := opts.files.reverse ++ remaining }

def header (o : Options) (timestamp title : String) (page : Nat) : String :=
  let label := s!"Page {page}"
  let spare := o.width.getD defaultPageWidth - timestamp.length - title.length - label.length
  let left := TextApplet.spaces (max 1 (spare / 2))
  let right := TextApplet.spaces (max 1 (spare - spare / 2))
  let margin := TextApplet.spaces o.margin
  s!"{margin}\n\n{margin}{timestamp}{left}{title}{right}{label}\n\n\n"

def rowCount (n cols : Nat) : Nat :=
  n / cols + if n % cols == 0 then 0 else 1

private def cells (n cols row : Nat) : Nat :=
  if row < n / cols then cols else n % cols

/-- When balancing columns, the first n % cols columns each get an extra
line. Count only those extras that precede the requested column. -/
private def linesBeforeColumn (n cols col : Nat) : Nat :=
  col * (n / cols) + min col (n % cols)

private def index (across : Bool) (n cols row col : Nat) : Nat :=
  if across then row * cols + col
  else linesBeforeColumn n cols col + row

/-- Neither filling order reads past a partial page. -/
private theorem index_lt (across : Bool) (n cols row col : Nat)
    (hr : row < rowCount n cols) (hc : col < cells n cols row) :
    index across n cols row col < n := by
  have total := Nat.div_add_mod n cols
  unfold rowCount at hr
  have rowBound : row ≤ n / cols := by split at hr <;> omega
  unfold cells at hc
  unfold index linesBeforeColumn
  split
  · rw [Nat.mul_comm row]
    split at hc
    · have bound := Nat.mul_le_mul_left cols (show row + 1 ≤ n / cols by omega)
      rw [Nat.mul_succ] at bound
      omega
    · rw [show row = n / cols by omega]
      omega
  · split at hc
    · have bound := Nat.mul_le_mul_right (n / cols) (show col + 1 ≤ cols by omega)
      rw [Nat.succ_mul] at bound
      omega
    · by_cases zero : cols = 0
      · subst cols
        simp at hc rowBound ⊢
        omega
      have lt := Nat.mod_lt n (Nat.pos_of_ne_zero zero)
      have bound := Nat.mul_le_mul_right (n / cols) (show col + 1 ≤ cols by omega)
      rw [Nat.succ_mul] at bound
      omega

private def spaceByte := ' '.toNat.toUInt8

/-- Count the tab stops crossed by a run of blanks. A single blank remains
a space even when the very next column is a tab stop. -/
private def tabsTo (pos goal : Nat) : Nat :=
  if pos + 1 < goal then goal / TabWidth.eight.value - pos / TabWidth.eight.value else 0

/-- When tabs are emitted, only the remainder past the last stop needs
spaces, even when the first tab started partway through an interval. -/
private theorem tabsTo_exact (pos goal : Nat) (h : 0 < tabsTo pos goal) :
    let width := TabWidth.eight.value
    (pos / width + tabsTo pos goal) * width + goal % width = goal := by
  by_cases gap : pos + 1 < goal
  · simp only [tabsTo, gap, ↓reduceIte, TabWidth.eight] at h ⊢
    omega
  · simp [tabsTo, gap] at h

private def pad (out : ByteArray) (pos goal : Nat) : ByteArray := Id.run do
  let mut out := out
  let tabs := tabsTo pos goal
  for _ in [:tabs] do out := out.push Ascii.Control.ht.byte
  let blanks := if tabs == 0 then goal - pos else goal % TabWidth.eight.value
  for _ in [:blanks] do out := out.push spaceByte
  return out

#guard pad .empty 7 8 == " ".toUTF8
#guard pad .empty 7 9 == "\t ".toUTF8
#guard pad .empty 6 16 == "\t\t".toUTF8

private def nextColumn (pos : Nat) (byte : UInt8) : Nat :=
  if byte == Ascii.Control.ht.byte then TabWidth.eight.next pos
  else if byte == Ascii.Control.bs.byte then pos - 1
  else if Ascii.isPrintable byte then pos + 1 else pos

#guard nextColumn 0 8 == 0 && nextColumn 3 8 == 2 && nextColumn 8 9 == 16
#guard nextColumn 0 32 == 1 && nextColumn 0 126 == 1 && nextColumn 0 127 == 0

private def column (o : Options) (out line : ByteArray) (start : Nat) (last : Bool) :
    ByteArray × Nat := Id.run do
  let mut out := out
  let mut printed := start
  let mut pos := 0
  for byte in line do
    let next := nextColumn pos byte
    if !o.joinLines && next > o.columnWidth then break
    if byte != spaceByte && (byte != Ascii.Control.ht.byte || o.divider == "\t") then
      out := (pad out printed (start + pos)).push byte
      printed := start + next
    pos := next
  if o.joinLines && !last then
    return (pad out printed (start + pos), start + pos)
  return (out, printed)

/-- The line number occupies one tab interval. Expand the separator in
multi-column mode because each column can begin between tab stops. -/
private def lineLabel (number : Nat) (multi : Bool) : ByteArray :=
  let digits := padLeft lineNumberWidth ' ' (toString number)
  let label := (digits.drop (digits.length - lineNumberWidth)).copy
  let sep := if multi then TextApplet.spaces (TabWidth.eight.value - lineNumberWidth) else "\t"
  (label ++ sep).toUTF8

#guard lineLabel 123456 true == "23456   ".toUTF8
#guard lineLabel 1 false == "    1\t".toUTF8

def renderRow (o : Options) (lines : Array ByteArray) (first : Nat)
    (row : Fin (rowCount lines.size o.columns)) : ByteArray := Id.run do
  let multi := o.columns != 1
  let sep := o.divider.toUTF8
  let mut out := if multi then pad .empty 0 o.margin
    else ByteArray.mk (Array.replicate o.margin spaceByte)
  let mut pos := o.margin
  let count := cells lines.size o.columns row.val
  for h : col in [:count] do
    let i := index o.across lines.size o.columns row.val col
    have hi : i < lines.size := index_lt o.across _ _ _ _ row.isLt h.2.1
    let mut line := lines[i]'hi
    if col != 0 then
      if !o.joinLines then
        let goal := o.margin + col * (o.columnWidth + sep.size)
        if o.divider == " " then
          out := pad out pos goal
        else
          out := (pad out pos (goal - sep.size)).fastAppend sep
        pos := goal
      else
        out := out.fastAppend sep
        pos := pos + sep.size
    if o.numbered then line := (lineLabel (first + i) multi).fastAppend line
    if multi then
      let (bytes, next) := column o out line pos (col + 1 == count)
      out := bytes
      pos := next
    else out := out.fastAppend line
  return out.push Ascii.Control.lf.byte

#guard (parse ["-T2a", "-w40", "-o", "4", "--", "-s"]).toOption.map
    (fun o => (o.columns, o.across, o.columnWidth, o.margin, o.files)) ==
  some (2, true, 19, 4, ["-s"])
#guard (parse ["-T", "-2", "-w2"]).toOption.isNone
#guard (parse ["-o0", "-l10"]).toOption.any fun o => o.rows == 10 && !o.headers
#guard (parse ["-l11"]).toOption.any fun o => o.rows == 1 && o.headers
#guard (parse ["-l1048577"]).toOption.isNone
#guard renderRow { columns := 2, width := some 40, across := true }
  #["beta 10".toUTF8, "alpha 2".toUTF8] 1 ⟨0, by decide⟩ == "beta 10\t\t    alpha 2\n".toUTF8
#guard renderRow { columns := 2, separator := some "," }
  #["a".toUTF8, "b".toUTF8, "c".toUTF8] 1 ⟨0, by decide⟩ == "a,c\n".toUTF8

end Lutils.Pr
