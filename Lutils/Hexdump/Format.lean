-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ascii
import Lutils.Shared.Dump

namespace Lutils.Hexdump

/-- A display consumes one block at a time. Built-in displays also print a
final offset. Custom displays emit only the requested format units. -/
structure Display where
  size : Nat
  row : Nat → ByteArray → String
  endWidth : Nat := 0

private def canonicalOffsetWidth : Nat := 8
private def decimalWordWidth : Nat := 5

def builtin (style : Dump.Style) (layout : Dump.Layout := .hexdump) : Display :=
  let width := if style == .canonical then canonicalOffsetWidth else Dump.defaultOffsetWidth
  { size := Dump.bytesPerRow
    row := fun atByte data =>
      Dump.offset (.hex width) atByte ++ Dump.formatRow style layout data ++ "\n"
    endWidth := width }

private inductive Conversion where
  | literal
  | offset (base : Dump.Radix)
  | unsigned (base : Dump.Radix)
  | upperHex
  | signed
  | printable

private structure Field where
  conversion : Conversion
  reps : Nat := 1
  bytes : Nat := 0
  width : Nat := 0
  zero : Bool := false
  before : String := ""
  after : String := ""

private def bitsPerByte : Nat := 8

/-- Partial words are zero-extended. A wholly absent word is space-filled
by the caller instead. -/
private def word (data : ByteArray) (start count : Nat) : Nat := Id.run do
  let mut value := 0
  for i in [:count] do
    if h : start + i < data.size then
      value := value + (data[start + i].toNat <<< (bitsPerByte * i))
  return value

/-- The upper half of a two's-complement word encodes negative values.
Subtract one full range to recover the signed integer before padding. -/
def signedWord (bytes value : Nat) : Int :=
  let modulus := UInt8.size ^ bytes
  if 2 * value < modulus then Int.ofNat value
  else Int.ofNat value - Int.ofNat modulus

theorem signedWord_bounds (bytes value : Nat) (fits : value < UInt8.size ^ bytes) :
    let modulus := Int.ofNat (UInt8.size ^ bytes);
    -modulus ≤ 2 * signedWord bytes value ∧ 2 * signedWord bytes value < modulus := by
  dsimp only [signedWord]
  split <;> omega

#guard [0, 127, 128, 255].map (signedWord 1) == [0, 127, -128, -1]
#guard signedWord 2 0x8000 == -32768 && signedWord 8 0xffffffffffffffff == -1

private def Field.cell (f : Field) (atByte : Nat) (data : ByteArray) (i : Nat) : String := Id.run do
  if f.bytes > 0 && i >= data.size then return TextApplet.spaces f.width
  let n := word data i f.bytes
  let raw := match f.conversion with
    | .literal => ""
    | .offset base => Dump.digits base 0 (atByte + i)
    | .unsigned base => Dump.digits base 0 n
    | .upperHex => (Dump.digits .hex 0 n).toUpper
    | .signed => toString (signedWord f.bytes n)
    | .printable => String.singleton (Dump.printableChar n.toUInt8)
  if f.zero && raw.startsWith "-" then
    return "-" ++ padLeft (f.width - 1) '0' (raw.drop 1).copy
  return padLeft f.width (if f.zero then '0' else ' ') raw

private def render (fields : List Field) (atByte : Nat) (data : ByteArray) : String := Id.run do
  let mut text := ""
  let mut i := 0
  for f in fields do
    for j in [:f.reps] do
      text := text ++ f.before ++ f.cell atByte data i
      -- A repeated unit drops its last separator only on the final iteration.
      if j > 0 && j + 1 == f.reps && f.after.toList.getLast?.any isAsciiSpace then
        text := text ++ (f.after.dropEnd 1).copy
      else text := text ++ f.after
      i := i + f.bytes
  return text

def decimal : Display :=
  let field : Field :=
    { conversion := .unsigned .decimal, reps := Dump.bytesPerRow / Dump.bytesPerWord
      bytes := Dump.bytesPerWord, width := decimalWordWidth, zero := true, before := "   " }
  { size := Dump.bytesPerRow
    row := fun atByte data =>
      Dump.offset (.hex Dump.defaultOffsetWidth) atByte ++ render [field] atByte data ++ "\n"
    endWidth := Dump.defaultOffsetWidth }

/-- An unknown escape quotes the next character. A trailing backslash
has no character to quote and contributes nothing. -/
private def escapes (text : String) : String :=
  go "" text.toList
where
  go (out : String) : List Char → String
    | [] | ['\\'] => out
    | '\\' :: c :: cs =>
      let decoded := ((Ascii.Control.ofEscape? c).map Ascii.Control.char).getD c
      go (out.push decoded) cs
    | c :: cs => go (out.push c) cs

#guard escapes "\\a\\b\\f\\n\\r\\t\\v" == "\x07\x08\x0c\n\r\t\x0b"
#guard escapes "A\\\\B\\q\\é\\" == "A\\Bqé"

private def defaultIntegerBytes : Nat := 4
private def maxFormatCount : Nat := 1024 * 1024
private def maxRowBytes : Nat := 1024 * 1024
-- Reserve room for unpadded values, including 22-digit octal integers.
private def minFieldBudgetBytes : Nat := 24

private def count (s : String) (fallback : Nat) : Except String Nat := do
  let text := s.trimAscii.copy
  if text.isEmpty then return fallback
  let n ← TextApplet.parseNatural text
  if n == 0 || n > maxFormatCount then throw "format count out of range"
  return n

private def field (header body : String) : Except String Field := do
  let (reps, bytes) ← match header.splitOn "/" with
    | [r, b] => do pure (← count r 1, ← count b 0)
    | [r] => do pure (← count r 1, 0)
    | _ => throw "invalid format unit"
  let pieces := (escapes body).splitOn "%"
  if let [text] := pieces then
    if bytes != 0 then throw "expected a conversion"
    return { conversion := .literal, reps, before := text }
  let [before, spec] := pieces | throw "expected one conversion per unit"
  let (digits, rest) := spec.toList.span Char.isDigit
  let width ← count (String.ofList digits) 0
  let parsed : Conversion × Nat × List Char ← match rest with
    | 'x' :: cs => pure (.unsigned .hex, defaultIntegerBytes, cs)
    | 'X' :: cs => pure (.upperHex, defaultIntegerBytes, cs)
    | 'u' :: cs => pure (.unsigned .decimal, defaultIntegerBytes, cs)
    | 'o' :: cs => pure (.unsigned .octal, defaultIntegerBytes, cs)
    | 'd' :: cs | 'i' :: cs => pure (.signed, defaultIntegerBytes, cs)
    | '_' :: 'p' :: cs => pure (.printable, 1, cs)
    | '_' :: 'a' :: 'x' :: cs => pure (.offset .hex, 0, cs)
    | '_' :: 'a' :: 'd' :: cs => pure (.offset .decimal, 0, cs)
    | '_' :: 'a' :: 'o' :: cs => pure (.offset .octal, 0, cs)
    | _ => throw "unsupported hexdump conversion"
  let (conversion, defaultSize, tail) := parsed
  let size := if bytes == 0 then defaultSize else bytes
  if defaultSize == defaultIntegerBytes then
    unless [1, 2, 4, 8].contains size do throw "invalid integer byte count"
  else if size != defaultSize then throw "invalid byte count"
  return { conversion, reps, bytes := size, width, zero := digits.head? == some '0',
           before, after := String.ofList tail }

private def units (acc : List Field) : List String → Except String (List Field)
  | [s] => if s.trimAscii.copy.isEmpty then .ok acc.reverse else .error "missing quoted format"
  | header :: body :: rest => do
    let unit ← field header body
    units (unit :: acc) rest
  | [] => .error "unterminated format"

def custom (format : String) : Except String Display := do
  let fields ← units [] (format.splitOn "\"")
  let size : Nat := fields.foldl (fun n f => n + f.reps * f.bytes) 0
  if size == 0 then throw "format consumes no bytes"
  -- Bound expansion across all units before allocating any padding.
  let budget : Nat := fields.foldl (fun n f =>
    n + f.reps * (f.before.utf8ByteSize + max minFieldBudgetBytes f.width + f.after.utf8ByteSize)) 0
  if budget > maxRowBytes then throw "format row too wide"
  return { size, row := render fields }

#guard (custom "1/1 \"%02x\"").toOption.any fun d => d.size == 1 && d.row 0 "a".toUTF8 == "61"
#guard (custom "2/2 \"%06d \"").toOption.any fun d =>
  d.row 0 (ByteArray.mk #[0xfe, 0xff, 0xff]) == "-00002 000255"
#guard (custom "\"%04_ax \" 3/1 \"%02X \" \"\\n\"").toOption.any fun d =>
  d.row 15 (ByteArray.mk #[255, 10]) == "000f FF 0A   \n"
#guard (custom "1/3 \"%x\"").toOption.isNone
#guard (custom "\"abc\"").toOption.isNone
#guard (custom "1/1 \"%02x").toOption.isNone

end Lutils.Hexdump
