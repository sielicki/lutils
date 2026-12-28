-- SPDX-License-Identifier: Apache-2.0
namespace Lutils.Ascii

/-- The C0 controls in ASCII order, followed by the separate delete code. -/
inductive Control where
  | nul | soh | stx | etx | eot | enq | ack | bel
  | bs | ht | lf | vt | ff | cr | so | si
  | dle | dc1 | dc2 | dc3 | dc4 | nak | syn | etb
  | can | em | sub | esc | fs | gs | rs | us
  | del
  deriving DecidableEq, BEq, Repr

namespace Control

/-- The first 32 constructor indices are the C0 codes. The independent
decoder and round-trip proof below check this ordering. -/
def byte (c : Control) : UInt8 :=
  if c == .del then 0x7f else c.ctorIdx.toUInt8

def char (c : Control) : Char := Char.ofNat c.byte.toNat

def ofByte? : UInt8 → Option Control
  | 0x00 => some .nul | 0x01 => some .soh | 0x02 => some .stx
  | 0x03 => some .etx | 0x04 => some .eot | 0x05 => some .enq
  | 0x06 => some .ack | 0x07 => some .bel | 0x08 => some .bs
  | 0x09 => some .ht | 0x0a => some .lf | 0x0b => some .vt
  | 0x0c => some .ff | 0x0d => some .cr | 0x0e => some .so
  | 0x0f => some .si | 0x10 => some .dle | 0x11 => some .dc1
  | 0x12 => some .dc2 | 0x13 => some .dc3 | 0x14 => some .dc4
  | 0x15 => some .nak | 0x16 => some .syn | 0x17 => some .etb
  | 0x18 => some .can | 0x19 => some .em | 0x1a => some .sub
  | 0x1b => some .esc | 0x1c => some .fs | 0x1d => some .gs
  | 0x1e => some .rs | 0x1f => some .us | 0x7f => some .del
  | _ => none

theorem ofByte_byte (c : Control) : ofByte? c.byte = some c := by
  cases c <;> rfl

theorem byte_injective {a b : Control} (h : a.byte = b.byte) : a = b := by
  apply Option.some.inj
  rw [← ofByte_byte, ← ofByte_byte, h]

/-- Standard mnemonics. Table layout and applet-specific aliases belong to the caller. -/
def mnemonic : Control → String
  | .nul => "NUL" | .soh => "SOH" | .stx => "STX" | .etx => "ETX"
  | .eot => "EOT" | .enq => "ENQ" | .ack => "ACK" | .bel => "BEL"
  | .bs => "BS" | .ht => "HT" | .lf => "LF" | .vt => "VT"
  | .ff => "FF" | .cr => "CR" | .so => "SO" | .si => "SI"
  | .dle => "DLE" | .dc1 => "DC1" | .dc2 => "DC2" | .dc3 => "DC3"
  | .dc4 => "DC4" | .nak => "NAK" | .syn => "SYN" | .etb => "ETB"
  | .can => "CAN" | .em => "EM" | .sub => "SUB" | .esc => "ESC"
  | .fs => "FS" | .gs => "GS" | .rs => "RS" | .us => "US"
  | .del => "DEL"

def ofEscape? : Char → Option Control
  | 'a' => some .bel
  | 'b' => some .bs
  | 'f' => some .ff
  | 'n' => some .lf
  | 'r' => some .cr
  | 't' => some .ht
  | 'v' => some .vt
  | _ => none

def escapeLetter? : Control → Option Char
  | .bel => some 'a'
  | .bs => some 'b'
  | .ff => some 'f'
  | .lf => some 'n'
  | .cr => some 'r'
  | .ht => some 't'
  | .vt => some 'v'
  | _ => none

theorem escape_roundtrip (c : Control) (letter : Char) (h : c.escapeLetter? = some letter) :
    ofEscape? letter = some c := by
  cases c <;> simp [escapeLetter?] at h <;> subst letter <;> rfl

end Control

private def between (lo hi : Char) (b : UInt8) : Bool :=
  lo.toNat.toUInt8 ≤ b && b ≤ hi.toNat.toUInt8

def isControl (b : UInt8) : Bool := b < ' '.toNat.toUInt8 || b == Control.del.byte
def isPrintable := between ' ' '~'
def isGraphic := between '!' '~'
def isDigit := between '0' '9'
def isUpper := between 'A' 'Z'
def isLower := between 'a' 'z'
def isAlpha (b : UInt8) : Bool := isLower b || isUpper b
def isAlnum (b : UInt8) : Bool := isDigit b || isAlpha b
def isWord (b : UInt8) : Bool := isAlnum b || b == '_'.toNat.toUInt8
def isHexDigit (b : UInt8) : Bool := isDigit b || between 'A' 'F' b || between 'a' 'f' b
def isSpace (b : UInt8) : Bool :=
  b == ' '.toNat.toUInt8 || (Control.ht.byte ≤ b && b ≤ Control.cr.byte)

private def caseOffset := ('a'.toNat - 'A'.toNat).toUInt8

def toLower (b : UInt8) : UInt8 := if isUpper b then b + caseOffset else b
def toUpper (b : UInt8) : UInt8 := if isLower b then b - caseOffset else b

/-- Even the last lowercase letter maps strictly below the lowercase range. -/
theorem toUpper_idempotent (b : UInt8) : toUpper (toUpper b) = toUpper b := by
  by_cases h : isLower b = true
  · have range := h
    simp only [isLower, between, Bool.and_eq_true, decide_eq_true_eq] at range
    have fits : caseOffset ≤ b := UInt8.le_trans (show caseOffset ≤ 'a'.toNat.toUInt8 by decide) range.1
    have below : ¬ 'a'.toNat.toUInt8 ≤ b - caseOffset := by
      rw [UInt8.le_iff_toNat_le, UInt8.toNat_sub_of_le _ _ fits]
      have upper := UInt8.le_iff_toNat_le.mp range.2
      have gap : 'z'.toNat.toUInt8.toNat - caseOffset.toNat < 'a'.toNat.toUInt8.toNat := by decide
      omega
    have outside : isLower (b - caseOffset) = false := by
      unfold isLower between
      rw [decide_eq_false below, Bool.false_and]
    simp [toUpper, h, outside]
  · simp [toUpper, h]

/-- Byte-oriented matching uses case folding only when the caller requests it. -/
def foldCase (insensitive : Bool) (b : UInt8) : UInt8 :=
  if insensitive then toLower b else b

/-- Neither case conversion can change a byte of a multibyte UTF-8 sequence. -/
theorem case_nonAscii (b : UInt8) (h : 128 ≤ b.toNat) : toUpper b = b ∧ toLower b = b := by
  have outside (lo hi : Char) (bound : hi.toNat.toUInt8.toNat < 128) :
      between lo hi b = false := by
    have above : ¬ b ≤ hi.toNat.toUInt8 := by
      rw [UInt8.le_iff_toNat_le]
      omega
    simp [between, above]
  have lower : isLower b = false := outside 'a' 'z' (by decide)
  have upper : isUpper b = false := outside 'A' 'Z' (by decide)
  simp [toUpper, toLower, lower, upper]

theorem control_not_printable (c : Control) : isPrintable c.byte = false := by
  cases c <;> decide

-- Check the decoder in the other direction too, including all non-ASCII bytes.
#guard (List.range UInt8.size).all fun n =>
  let b := n.toUInt8
  (Control.ofByte? b).map Control.byte == (if isControl b then some b else none)

#guard Control.ofByte? 10 == some .lf && Control.ofByte? 127 == some .del
#guard [32, 126, 128, 255].all fun b => (Control.ofByte? b).isNone
#guard isPrintable 32 && !isGraphic 32 && isGraphic 126 && !isPrintable 127
#guard [9, 10, 11, 12, 13, 32].all isSpace && !isSpace 8 && !isSpace 14
#guard toLower 65 == 97 && toUpper 122 == 90 && toLower 64 == 64 && toUpper 255 == 255

end Lutils.Ascii
