-- SPDX-License-Identifier: Apache-2.0
namespace Lutils.UuFormat

def classicHeader := "begin"
def base64Header := "begin-base64"
def classicEnd := "end"
def base64End := "===="

/-- Both encoders wrap after 45 input bytes. Only classic lines declare this count. -/
def maxLineBytes : Nat := 45

abbrev digitBits : Nat := 6
abbrev Sextet := BitVec digitBits
def digitRadix : Nat := 2 ^ digitBits
def bytesPerGroup : Nat := 3

-- Classic digits start at space. Emit a backtick for zero to avoid
-- trailing spaces, but accept both spellings when reading.
def digitOffset : Nat := ' '.toNat
def zeroDigit : Char := '`'

def encodeDigit (digit : Sextet) : UInt8 :=
  if digit.toNat == 0 then zeroDigit.toNat.toUInt8
  else (digit.toNat + digitOffset).toUInt8

def decodeDigit? (code : Nat) : Option Sextet :=
  if digitOffset ≤ code && code ≤ zeroDigit.toNat then
    some (BitVec.ofNat digitBits (code - digitOffset))
  else none

theorem digit_roundtrip : ∀ d : Sextet, decodeDigit? (encodeDigit d).toNat = some d := by
  decide

#guard maxLineBytes < digitRadix && zeroDigit.toNat == digitOffset + digitRadix
#guard decodeDigit? ' '.toNat == some 0 && decodeDigit? '`'.toNat == some 0

@[inline] private def splitBits (high low : Nat) (bits : BitVec (high + low)) :
    BitVec high × BitVec low :=
  (bits.extractLsb' low high, bits.extractLsb' 0 low)

private theorem splitBits_append {m n : Nat} (hi : BitVec m) (lo : BitVec n) :
    splitBits m n (hi ++ lo) = (hi, lo) := by
  simp only [splitBits, BitVec.extractLsb'_append_eq_left, BitVec.extractLsb'_append_eq_right]

private theorem append_splitBits (m n : Nat) (bits : BitVec (m + n)) :
    (splitBits m n bits).1 ++ (splitBits m n bits).2 = bits :=
  BitVec.extractLsb'_append_extractLsb' (w := m) (len := n) (x := bits)

/-- Reading the 24 bits most significant first, only the two middle
sextets straddle byte boundaries. -/
def toSextets (a b c : UInt8) : Sextet × Sextet × Sextet × Sextet :=
  let first := splitBits 6 2 a.toBitVec
  let middle := splitBits 4 4 b.toBitVec
  let lastByte := splitBits 2 6 c.toBitVec
  (first.1, first.2 ++ middle.1, middle.2 ++ lastByte.1, lastByte.2)

/-- Split the two straddling sextets at the original byte boundaries. -/
def fromSextets (x y z w : Sextet) : UInt8 × UInt8 × UInt8 :=
  let left := splitBits 2 4 y
  let right := splitBits 4 2 z
  (⟨x ++ left.1⟩, ⟨left.2 ++ right.1⟩, ⟨right.2 ++ w⟩)

theorem sextets_roundtrip (a b c : UInt8) :
    let (x, y, z, w) := toSextets a b c
    fromSextets x y z w = (a, b, c) := by
  simp only [toSextets, fromSextets, splitBits_append, append_splitBits]

-- Accept special mode bits in a header, but store and restore only rwx bits.
def maxHeaderMode : Nat := 0o7777
def permissionMask : Nat := 0o777

end Lutils.UuFormat
