-- SPDX-License-Identifier: Apache-2.0
/- fold utility implementation. -/
import Lutils.Shared.AsciiClass
import Lutils.Shared.TextApplet
import Lutils.Shared.Locale
import Lutils.Shared.TabStops
import Lutils.Shared.UnicodeWidth

namespace Lutils

-- Every single-byte character except these cursor controls occupies one cell.
private def foldColumn (column : Nat) (c : Char) : Nat :=
  if c == Ascii.Control.ht.char then TabWidth.eight.next column
  else if c == Ascii.Control.cr.char then 0
  else if c == Ascii.Control.bs.char then column - 1
  else column + (if c.utf8Size == 1 then 1 else unicodeScalarCells c.toNat)

private theorem foldColumn_tab (column : Nat) :
    foldColumn column '\t' = (column / 8 + 1) * 8 := by
  change TabWidth.eight.next column = _
  exact (TabWidth.eight.next_eq_mul column).trans (Nat.mul_comm _ _)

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
    simp only [scanColumns_push, foldColumnStep]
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
#guard foldColumns "1234567\tX" 8 == "1234567\t\nX"
#guard foldColumns "12345678\t" 8 == "12345678\n\t"
#guard foldColumns "ab\x08c\rd" 2 == "ab\x08c\rd"
#guard foldColumns "e\u0301界x" 3 == "e\u0301界\nx"

private def foldBytes (data : ByteArray) (width : Nat) : ByteArray := Id.run do
  let mut output := ByteArray.empty
  let mut column := 0
  for byte in data do
    if byte == Ascii.Control.lf.byte then
      column := 0
    else
      if column == width then
        output := output.push Ascii.Control.lf.byte
        column := 0
      column := column + 1
    output := output.push byte
  return output

namespace Fold

-- Only the word after the last blank can still move to the next line.
private structure State where
  column : Nat := 0
  wordColumn : Option Nat := none
  word : ByteArray := ByteArray.empty
  incomplete : ByteArray := ByteArray.empty

private structure Wrap where
  afterBlank : Bool
  beforeChar : Bool
  column : Nat

-- The suffix is measured from column zero as we read it. It can still
-- leave too little room for the next character, e.g. an overwide tab.
@[inline] private def wrap (width column : Nat) (wordColumn : Option Nat)
    (advance : Nat → Nat) : Wrap :=
  let next := advance column
  if next ≤ width then ⟨false, false, next⟩
  else
    let base := wordColumn.getD column
    let moved := advance base
    if moved ≤ width then ⟨wordColumn.isSome, false, moved⟩
    else ⟨wordColumn.isSome, base != 0, advance 0⟩

/-- Only a character wider than the entire line can exceed the requested width. -/
private theorem wrap_bound (width column : Nat) (wordColumn : Option Nat) (advance : Nat → Nat) :
    (wrap width column wordColumn advance).column ≤ max width (advance 0) := by
  simp only [wrap]
  split
  next fits => exact Nat.le_trans fits (Nat.le_max_left ..)
  next =>
    split
    next fits => exact Nat.le_trans fits (Nat.le_max_left ..)
    next => exact Nat.le_max_right ..

private def isBlank (c : Char) : Bool :=
  let n := c.toNat
  if n < UInt8.size then Ascii.Class.blank.test n.toUInt8
  else n == 0x1680 || (0x2000 ≤ n && n ≤ 0x200a && n != 0x2007) ||
    n == 0x205f || n == 0x3000

-- Only valid leading bytes can begin a scalar spanning two input chunks.
private def startsMultibyte (b : UInt8) : Bool := 0xc2 ≤ b && b ≤ 0xf4
private def maxScalarBytes : Nat := 4

/-- Preserve the original bytes, including invalid UTF-8. A character may straddle two reads. -/
private def spacesChunk (width : Nat) (bytes unicode eof : Bool) (s : State)
    (input : ByteArray) : State × ByteArray := Id.run do
  let data := if s.incomplete.isEmpty then input else s.incomplete ++ input
  let mut out := ByteArray.empty
  let mut column := s.column
  let mut word := s.word
  let mut wordColumn := s.wordColumn
  let mut offset := 0
  for h : i in [:data.size] do
    if i < offset then continue
    let b := data[i]
    let mut c := Char.ofNat b.toNat
    let mut size := 1
    if unicode && startsMultibyte b then
      if let some decoded := data.utf8DecodeChar? i then
        c := decoded
        size := c.utf8Size
      else if !eof && i + maxScalarBytes > data.size then break
    offset := i + size
    let emit := fun (buf : ByteArray) =>
      if size == 1 then buf.push b else data.copySlice i buf buf.size size false
    let advance := fun col =>
      if c == '\n' then 0 else if bytes then col + size else foldColumn col c
    let decision := wrap width column wordColumn advance
    column := decision.column
    if decision.afterBlank then
      out := (out.push Ascii.Control.lf.byte).fastAppend word
      word := ByteArray.empty
      wordColumn := none
    if decision.beforeChar then out := out.push Ascii.Control.lf.byte
    if c == '\n' || isBlank c then
      out := emit (out.fastAppend word)
      word := ByteArray.empty
      wordColumn := if c == '\n' then none else some 0
    else if let some previous := wordColumn then
      word := emit word
      wordColumn := some (advance previous)
    else
      out := emit out
  return (⟨column, wordColumn, word, data.extract offset data.size⟩, out)

private def spaces (width : Nat) (bytes unicode : Bool) : ByteStreamTransducer State Unit :=
  { initial := {}
    step := spacesChunk width bytes unicode false
    finish := fun s =>
      let (last, out) := spacesChunk width bytes unicode true s ByteArray.empty
      (out.fastAppend last.word, ()) }

-- In a short option cluster, w consumes the rest or the next argument.
private def expandShort (arg : String) : List String := Id.run do
  if !arg.startsWith "-" || arg.startsWith "--" || arg.length ≤ 2 then return [arg]
  let (flags, rest) := arg.toList.tail.span (fun c => c == 'b' || c == 's')
  if !rest.isEmpty && rest.head? != some 'w' then return [arg]
  let expanded := flags.map (fun c => "-".push c)
  return if rest.isEmpty then expanded else expanded ++ [String.ofList ('-' :: rest)]

private def defaultWidth : Nat := 80

private def options (args : List String) : Except String (TextApplet.Args × Nat) := do
  let (before, positional) := splitDoubleDash args
  let opts ← TextApplet.parseArgs (before.flatMap expandShort)
    ["-b", "--bytes", "-s", "--spaces"] ["-w", "--width"]
  let width ← TextApplet.parseWidth opts (toString defaultWidth)
  return ({ opts with operands := opts.operands ++ positional }, width)

#guard (options []).toOption.map Prod.snd == some 80
#guard (options ["-bsw4", "--", "-sw"]).toOption.any fun (opts, width) =>
  opts.has "-b" && opts.has "-s" && width == 4 && opts.operands == ["-sw"]
#guard (options ["-sw", "0"]).toOption.isNone
#guard
  let f := spaces 5 false true
  let (s, a) := f.step f.initial "ab c".toUTF8
  let (t, b) := f.step s "def".toUTF8
  a ++ b ++ (f.finish t).1 == "ab \ncdef".toUTF8
#guard
  let f := spaces 4 false true
  let (s, a) := f.step f.initial ("a ".toUTF8.push 0xe7)
  let (t, b) := f.step s (ByteArray.mk #[0x95, 0x8c, 0x62])
  a ++ b ++ (f.finish t).1 == "a \n界b".toUTF8

end Fold

def runFold : Applet := TextApplet.run "fold [-bs] [-w WIDTH] [FILE]..." fun args => do
  let (opts, width) ← IO.ofExcept (Fold.options args)
  let bytes := opts.has "-b" || opts.has "--bytes"
  let files := operandsOrStdin opts.operands
  if opts.has "-s" || opts.has "--spaces" then
    let transducer := Fold.spaces width bytes (← unicodeLocale)
    for file in files do runByteStream file .sixtyFourKiB transducer
  else
    for file in files do
      if bytes then writeStdout (foldBytes (← readOperandBytes file) width)
      else putStr (foldColumns (← readOperandText file) width)
  return exitOk

/-- Standalone entry point for `fold`. -/
abbrev FoldApplet := AppletTag "fold" runFold

end Lutils
