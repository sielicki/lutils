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
def middleLength : Nat := 10
def highLength : Nat := 18
def maxLength : Nat := highLength + 255
def firstDirectSlot : Nat := 14
def endDistanceCode : Nat := 0xffffffff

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
