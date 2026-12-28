-- SPDX-License-Identifier: Apache-2.0
namespace Lutils.Hex

def lowerDigits := "0123456789abcdef".toList
def radix := lowerDigits.length

private def accumulate (n : Nat) : List Char → Option Nat
  | [] => some n
  | c :: rest =>
    let digit := lowerDigits.idxOf c
    if digit < radix then accumulate (n * radix + digit) rest else none

/-- Read an unprefixed lowercase field. An empty field contributes zero. -/
def parseLower? (s : String) : Option Nat := accumulate 0 s.toList

private theorem accumulate_valid (n : Nat) (cs : List Char) :
    (accumulate n cs).isSome = true ↔ ∀ c ∈ cs, c ∈ lowerDigits := by
  induction cs generalizing n with
  | nil => simp [accumulate]
  | cons c cs ih =>
    by_cases h : c ∈ lowerDigits
    · have good : lowerDigits.idxOf c < radix := List.idxOf_lt_length_of_mem h
      simp [accumulate, good, h, ih]
    · have bad : ¬ lowerDigits.idxOf c < radix := fun lt => h (List.idxOf_lt_length_iff.mp lt)
      simp [accumulate, bad, h]

theorem parseLower_valid (s : String) :
    (parseLower? s).isSome = true ↔ ∀ c ∈ s.toList, c ∈ lowerDigits :=
  accumulate_valid 0 s.toList

#guard parseLower? "" == some 0
#guard parseLower? "00ff" == some 255
#guard ["0x10", " 1", "FF", "aG"].all (fun s => (parseLower? s).isNone)

end Lutils.Hex
