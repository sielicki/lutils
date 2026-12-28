-- SPDX-License-Identifier: Apache-2.0

namespace Lutils.Compression.LzmaModel

-- The range coder begins with a zero byte and a 32-bit code.
def rangeBytes : Nat := 5
def initialRange : Nat := 0xffffffff
def normalizationLimit : Nat := 0x01000000

def probabilityBits : Nat := 11
def probabilityScale : Nat := 2 ^ probabilityBits
def initialProbability : Nat := probabilityScale / 2
private def adaptationDivisor : Nat := 32

/-- Move the estimated probability of zero towards the observed bit. -/
@[inline] def adapt (p : Nat) (one : Bool) : Nat :=
  if one then p - p / adaptationDivisor else p + (probabilityScale - p) / adaptationDivisor

/-- Starting at 1024, neither branch of the probability model can disappear. -/
theorem adapt_bounds (p : Nat) (one : Bool) (lo : 31 ≤ p) (hi : p ≤ 2017) :
    31 ≤ adapt p one ∧ adapt p one ≤ 2017 := by
  unfold adapt adaptationDivisor
  rw [show probabilityScale = 2048 by decide]
  split <;> omega

-- Each literal context has one ordinary tree and two prediction trees.
def literalTreeSize : Nat := 3 * 256
def minLength : Nat := 2
def middleLength : Nat := 10
def highLength : Nat := 18
def maxLength : Nat := highLength + 255

def slotBits : Nat := 6
def slotsPerTree : Nat := 2 ^ slotBits
def distanceContexts : Nat := 4
def firstSuffixSlot : Nat := 4
def firstDirectSlot : Nat := 14
def alignmentBits : Nat := 4
def endDistanceCode : Nat := 0xffffffff

/-- Lengths 2, 3 and 4 each have their own slot tree. Longer matches share the last tree. -/
def slotTreeOffset (len : Nat) : Nat :=
  slotsPerTree * min (distanceContexts - 1) (len - minLength)

/-- Codes 0 through 3 fit in the slot itself. Larger codes use a pair of
slots per leading bit position. The next bit selects the even or odd slot. -/
def distanceSlot (code : Nat) : Nat :=
  if code < firstSuffixSlot then code else
    let top := code.log2
    let secondBit := (code >>> (top - 1)) % 2
    2 * top + secondBit

/-- Halving the slot recovers the top bit position. The slot already
accounts for the bit below it, leaving just the low bits to transmit. -/
def suffixBits (slot : Nat) : Nat := slot / 2 - 1

/-- Start of the slot's range. Its leading bits are binary 10 or 11. -/
def distanceBase (slot : Nat) : Nat :=
  if slot < firstSuffixSlot then slot else (2 + slot % 2) <<< suffixBits slot

/-- For long distances the low alignment bits still use a probability tree.
Only the intervening bits are sent directly, most significant first. -/
def directBits (slot : Nat) : Nat := suffixBits slot - alignmentBits

theorem directBits_split (slot : Nat) (long : firstDirectSlot ≤ slot) :
    directBits slot + alignmentBits = suffixBits slot := by
  unfold firstDirectSlot at long
  unfold directBits suffixBits alignmentBits
  omega

/-- Every 32-bit distance code, including the stream terminator, fits in the slot tree. -/
theorem distanceSlot_fits (code : Nat) (fits : code < 2 ^ 32) :
    distanceSlot code < slotsPerTree := by
  rw [show slotsPerTree = 64 by decide]
  unfold distanceSlot firstSuffixSlot
  split
  · omega
  · have top := (Nat.log2_lt (k := 32) (show code ≠ 0 by omega)).mpr fits
    dsimp only
    omega

/-- The decoder's slot base and the low bits sent by the encoder recover
the original zero-based distance without truncation. -/
theorem distance_roundtrip (code : Nat) :
    distanceBase (distanceSlot code) + code % 2 ^ suffixBits (distanceSlot code) = code := by
  by_cases short : code < firstSuffixSlot
  · rw [distanceSlot, ite_eq_left short, distanceBase, ite_eq_left short]
    unfold firstSuffixSlot at short
    have width : suffixBits code = 0 := by unfold suffixBits; omega
    rw [width, Nat.pow_zero, Nat.mod_one, Nat.add_zero]
  · have big : 4 ≤ code := Nat.le_of_not_gt short
    have nz : code ≠ 0 := by omega
    have top : 2 ≤ code.log2 := (Nat.le_log2 nz).mpr big
    let k := code.log2 - 1
    let leading := code / 2 ^ k
    have bounds : 2 ^ k * 2 ≤ code ∧ code < 2 ^ k * 2 * 2 :=
      (Nat.log2_eq_iff (k := k + 1) nz).mp (by omega)
    have lo : 2 ≤ leading := (Nat.le_div_iff_mul_le (Nat.two_pow_pos k)).mpr (by omega)
    have hi : leading < 4 := (Nat.div_lt_iff_lt_mul (Nat.two_pow_pos k)).mpr (by omega)
    let slot := 2 * code.log2 + leading % 2
    have encoded : distanceSlot code = slot := by
      simp only [distanceSlot, ite_eq_right short, Nat.shiftRight_eq_div_pow, slot, leading, k]
    have long : ¬slot < firstSuffixSlot := by unfold firstSuffixSlot; omega
    have width : suffixBits slot = k := by unfold suffixBits; omega
    have head : 2 + slot % 2 = leading := by omega
    rw [encoded, distanceBase, ite_eq_right long, width, head, Nat.shiftLeft_eq]
    exact Nat.div_add_mod' code (2 ^ k)

#guard [2, 3, 4, 5, 273].map slotTreeOffset == [0, 64, 128, 192, 192]
#guard [0, 3, 4, 5, 6, 7, 8, 127, 128, 0xffffffff].map distanceSlot ==
  [0, 3, 4, 4, 5, 5, 6, 13, 14, 63]
#guard [3, 4, 5, 13, 14, 63].map suffixBits == [0, 1, 1, 5, 6, 30]
#guard [3, 4, 5, 13, 14, 63].map distanceBase == [3, 4, 6, 96, 128, 0xc0000000]

-- LZMA2 control bytes. For compressed chunks the low five bits also
-- carry the high part of the unpacked size, so these are lower bounds.
def endMarker : UInt8 := 0
def storedReset : UInt8 := 1
def storedContinue : UInt8 := 2
def compressed : UInt8 := 0x80
def resetState : UInt8 := 0xa0
def resetProperties : UInt8 := 0xc0
def compressedReset : UInt8 := 0xe0
def defaultProperties : UInt8 := 0x5d  -- lc=3, lp=0, pb=2

end Lutils.Compression.LzmaModel
