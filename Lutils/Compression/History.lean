-- SPDX-License-Identifier: Apache-2.0
namespace Lutils.Compression

/-- Recompute the source index after every push so a match can copy itself. -/
def copyMatch (distance : Nat) (positive : 0 < distance) :
    Nat → (out : ByteArray) → distance ≤ out.size → ByteArray
  | 0, out, _ => out
  | n + 1, out, valid =>
    let byte := out[out.size - distance]'(by omega)
    copyMatch distance positive n (out.push byte) (by rw [ByteArray.size_push]; omega)

theorem copyMatch_size (distance : Nat) (positive : 0 < distance)
    (n : Nat) (out : ByteArray) (valid : distance ≤ out.size) :
    (copyMatch distance positive n out valid).size = out.size + n := by
  induction n generalizing out with
  | zero => rfl
  | succ n ih =>
    rw [copyMatch, ih, ByteArray.size_push]
    omega

theorem copyMatch_prefix (d : Nat) (pos : 0 < d) (n : Nat) (out : ByteArray)
    (ok : d ≤ out.size) (i : Nat) (hi : i < out.size) :
    (copyMatch d pos n out ok)[i]! = out[i]! := by
  induction n generalizing out with
  | zero => rfl
  | succ n ih =>
    rw [copyMatch, ih _ _ (by rw [ByteArray.size_push]; omega)]
    exact ByteArray.getElem!_push_lt _ _ _ hi

/-- Every emitted byte equals the byte exactly d places before it in the
result. This covers a match longer than the distance, including d = 1. -/
theorem copyMatch_repeats (d : Nat) (pos : 0 < d) (n : Nat) (out : ByteArray)
    (ok : d ≤ out.size) (i : Nat) (hi : i < n) :
    (copyMatch d pos n out ok)[out.size + i]! =
      (copyMatch d pos n out ok)[out.size + i - d]! := by
  induction n generalizing out i with
  | zero => omega
  | succ n ih =>
    let next := out.push (out[out.size - d]'(by omega))
    have size : next.size = out.size + 1 := ByteArray.size_push
    have valid : d ≤ next.size := by omega
    rw [copyMatch]
    cases i with
    | zero =>
      change (copyMatch d pos n next valid)[out.size]! =
        (copyMatch d pos n next valid)[out.size - d]!
      rw [copyMatch_prefix d pos n next valid out.size (by omega),
        copyMatch_prefix d pos n next valid (out.size - d) (by omega)]
      unfold next
      rw [ByteArray.getElem!_push_eq, ByteArray.getElem!_push_lt _ _ _ (by omega),
        getElem!_pos _ _ (by omega)]
    | succ i =>
      rw [show out.size + (i + 1) = next.size + i by omega]
      exact ih next valid i (by omega)

end Lutils.Compression
