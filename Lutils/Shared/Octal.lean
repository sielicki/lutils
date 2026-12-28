-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except

namespace Lutils.Octal

def radix : Nat := 8

def isDigit (c : Char) : Bool := '0' ≤ c && c ≤ '7'

-- The next digit occupies the low three bits. The caller checks it first.
private def appendDigit (n : Nat) (c : Char) : Nat :=
  n * radix + (c.toNat - '0'.toNat)

inductive Error where
  | invalidDigit
  | overflow
  deriving DecidableEq

private def readDigits (limit : Option Nat) (n : Nat) : List Char → Except Error Nat
  | [] => .ok n
  | c :: rest =>
    if isDigit c then
      let next := appendDigit n c
      if limit.all (next ≤ ·) then readDigits limit next rest else .error .overflow
    else .error .invalidDigit

private theorem prefix_le_value (n : Nat) (digits : List Char) :
    n ≤ digits.foldl appendDigit n := by
  induction digits generalizing n with
  | nil => exact Nat.le_refl _
  | cons c cs ih =>
    have step : n ≤ appendDigit n c := by unfold appendDigit radix; omega
    exact Nat.le_trans step (ih _)

/-- Checking the bound after each digit never discards a value that would fit. -/
private theorem readDigits_iff (limit : Option Nat) (n value : Nat) (digits : List Char)
    (bound : limit.all (n ≤ ·) = true) :
    readDigits limit n digits = .ok value ↔
      digits.all isDigit = true ∧ digits.foldl appendDigit n = value ∧
        limit.all (value ≤ ·) = true := by
  induction digits generalizing n with
  | nil =>
    simp only [readDigits, Except.ok.injEq, List.foldl_nil]
    exact ⟨fun h => ⟨rfl, h, h ▸ bound⟩, fun h => h.2.1⟩
  | cons c cs ih =>
    simp only [readDigits, List.all_cons, Bool.and_eq_true, List.foldl_cons]
    split
    next valid =>
      split
      next fits =>
        rw [ih _ fits]
        simp [valid]
      next overflow =>
        constructor
        · intro impossible; contradiction
        · rintro ⟨_, rfl, le⟩
          apply False.elim
          apply overflow
          cases limit with
          | none => rfl
          | some max =>
            simp only [Option.all_some, decide_eq_true_eq] at le ⊢
            exact Nat.le_trans (prefix_le_value _ cs) le
    next invalid => simp [invalid]

/-- A complete octal field. Callers handle missing operands separately. -/
def parse (digits : List Char) (limit : Option Nat := none) : Except Error Nat :=
  if digits.isEmpty then .error .invalidDigit else readDigits limit 0 digits

theorem parse_bounded_iff (digits : List Char) (limit value : Nat) :
    parse digits (some limit) = .ok value ↔
      digits ≠ [] ∧ digits.all isDigit = true ∧
        digits.foldl appendDigit 0 = value ∧ value ≤ limit := by
  cases digits with
  | nil => simp [parse]
  | cons c cs =>
    have zero : (some limit).all (0 ≤ ·) = true := by simp
    simpa [parse] using readDigits_iff (some limit) 0 value (c :: cs) zero

/-- Three octal digits suffice to represent any byte. -/
def byteDigits : Nat := 3

/-- Return the low byte and digit count. A fourth digit belongs to the
next character and a missing digit after echo's \0 denotes NUL. -/
def escapeByte (input : List Char) : UInt8 × Nat :=
  let digits := (input.take byteDigits).takeWhile isDigit
  ((digits.foldl appendDigit 0).toUInt8, digits.length)

/-- Use all three digits so a following digit in the filename is unambiguous. -/
def quoteByte (byte : UInt8) : String :=
  let digits := Nat.toDigits radix byte.toNat
  String.ofList ('\\' :: (List.replicate (byteDigits - digits.length) '0' ++ digits))

#guard (List.range UInt8.size).all fun n =>
  match (quoteByte n.toUInt8).toList with
  | '\\' :: digits => escapeByte (digits ++ ['7']) == (n.toUInt8, byteDigits) && digits.length == byteDigits
  | _ => false

theorem escapeByte_consumed (input : List Char) :
    (escapeByte input).2 ≤ 3 ∧ (escapeByte input).2 ≤ input.length := by
  have short (xs : List Char) : (xs.takeWhile isDigit).length ≤ xs.length := by
    induction xs with
    | nil => exact Nat.le_refl _
    | cons c cs ih =>
      rw [List.takeWhile_cons]
      split
      · exact Nat.succ_le_succ ih
      · exact Nat.zero_le _
  have h := short (input.take byteDigits)
  rw [List.length_take] at h
  exact ⟨Nat.le_trans h (Nat.min_le_left _ _), Nat.le_trans h (Nat.min_le_right _ _)⟩

#guard parse "00777".toList (some 511) = .ok 511
#guard parse "1000".toList (some 511) = .error .overflow
#guard parse "78".toList = .error .invalidDigit
#guard escapeByte "3771".toList == (255, 3)
#guard escapeByte "400".toList == (0, 3)
#guard escapeByte "78".toList == (7, 1)

end Lutils.Octal
