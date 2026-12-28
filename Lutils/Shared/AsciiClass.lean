-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ascii

namespace Lutils.Ascii

/-- Named bracket expressions in the C locale. -/
inductive Class where
  | alnum | alpha | blank | cntrl | digit | graph
  | lower | print | punct | space | upper | xdigit
  deriving BEq, DecidableEq

namespace Class

def parse? : String → Option Class
  | "alnum" => some .alnum
  | "alpha" => some .alpha
  | "blank" => some .blank
  | "cntrl" => some .cntrl
  | "digit" => some .digit
  | "graph" => some .graph
  | "lower" => some .lower
  | "print" => some .print
  | "punct" => some .punct
  | "space" => some .space
  | "upper" => some .upper
  | "xdigit" => some .xdigit
  | _ => none

/-- Pattern matchers choose the predicate once, before scanning input bytes. -/
def test : Class → UInt8 → Bool
  | .alnum => isAlnum
  | .alpha => isAlpha
  | .blank => fun b => b == Control.ht.byte || b == ' '.toNat.toUInt8
  | .cntrl => isControl
  | .digit => isDigit
  | .graph => isGraphic
  | .lower => isLower
  | .print => isPrintable
  | .punct => fun b => isGraphic b && !isAlnum b
  | .space => isSpace
  | .upper => isUpper
  | .xdigit => isHexDigit

def test? (name : String) : Option (UInt8 → Bool) :=
  (parse? name).map test

private def bytes := (List.range UInt8.size).map UInt8.ofNat

private theorem mem_bytes (b : UInt8) : b ∈ bytes :=
  List.mem_map.mpr ⟨b.toNat, List.mem_range.mpr b.toNat_lt, UInt8.ofNat_toNat⟩

private def alphabet := bytes.filter isLower ++ bytes.filter isUpper

/-- `tr` pairs the two sets positionally. Preserve its lowercase-before-uppercase
order for mixed alphabets, and use byte order for the other classes. -/
def members : Class → List UInt8
  | .alpha => alphabet
  | .alnum => bytes.filter isDigit ++ alphabet
  | cls => bytes.filter cls.test

/-- Class expansion and pattern matching agree on every byte. -/
theorem mem_members (cls : Class) (b : UInt8) : b ∈ cls.members ↔ cls.test b = true := by
  cases cls <;>
    simp only [members, test, alphabet, List.mem_append, List.mem_filter, mem_bytes,
      true_and, isAlnum, isAlpha, Bool.or_eq_true]

#guard (parse? "cntrl").map members == some ((List.range 32).map UInt8.ofNat ++ [127])
#guard (parse? "space").map members == some [9, 10, 11, 12, 13, 32]
#guard (parse? "blank").map members == some [9, 32]
#guard (parse? "xdigit").map members == some "0123456789ABCDEFabcdef".toUTF8.toList
#guard (parse? "alpha").map members ==
  some "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ".toUTF8.toList
#guard (parse? "alnum").map members ==
  some "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ".toUTF8.toList
#guard (parse? "punct").map members == some "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~".toUTF8.toList
#guard (parse? "word").isNone

end Class
end Lutils.Ascii
