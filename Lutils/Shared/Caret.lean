-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ascii

namespace Lutils.Caret

private def metaBit : UInt8 := 0x80

/-- Toggle the ASCII '@' bit. The C0 controls become '@' through '_',
and DEL becomes '?'. -/
@[inline] private def key (byte : UInt8) : UInt8 :=
  byte ^^^ '@'.toNat.toUInt8

theorem key_printable (control : Ascii.Control) :
    Ascii.isPrintable (key control.byte) = true := by
  cases control <;> decide

theorem key_involutive (byte : UInt8) : key (key byte) = byte := by
  simp only [key, UInt8.xor_assoc, UInt8.xor_self, UInt8.xor_zero]

@[inline] private def appendAscii (out : ByteArray) (byte : UInt8) : ByteArray :=
  if Ascii.isControl byte then (out.push '^'.toNat.toUInt8).push (key byte)
  else out.push byte

/-- Render the high bit as M- before applying caret notation to the low
seven bits. Append directly to the caller's buffer for streaming cat. -/
@[inline] def append (out : ByteArray) (byte : UInt8) : ByteArray :=
  if byte < metaBit then appendAscii out byte
  else appendAscii ((out.push 'M'.toNat.toUInt8).push '-'.toNat.toUInt8) (byte - metaBit)

/-- The widest form has both a meta prefix and a caret pair, e.g. M-^?. -/
def maxWidth : Nat := 4

theorem append_bounds (out : ByteArray) (byte : UInt8) :
    out.size < (append out byte).size ∧ (append out byte).size ≤ out.size + maxWidth := by
  unfold append
  split <;> unfold appendAscii <;> split <;> simp only [ByteArray.size_push, maxWidth] <;> omega

#guard ([0, 31, 32, 126, 127, 128, 159, 160, 254, 255] : List UInt8).foldl append "x".toUTF8 ==
  "x^@^_ ~^?M-^@M-^_M- M-~M-^?".toUTF8

end Lutils.Caret
