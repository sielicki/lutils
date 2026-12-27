-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.ByteFold
import Lutils.Shared.Common

namespace Lutils.Tr

/-- Missing entries leave a byte unchanged. An empty table disables that operation. -/
structure Tables where
  translation : Array UInt8 := #[]
  deleted : Array Bool := #[]
  squeeze : Array Bool := #[]

/-- Delete before translating. Only bytes emitted after squeezing update the
previous byte, so deleted bytes never break a run. -/
@[inline] private def mapped? (tables : Tables) (prev : Option UInt8) (b : UInt8) : Option UInt8 :=
  if tables.deleted.getD b.toNat false then none
  else
    let out := tables.translation.getD b.toNat b
    if tables.squeeze.getD out.toNat false && prev == some out then none else some out

private abbrev Batch := Option UInt8 × ByteArray

@[inline] private def emit (tables : Tables) (batch : Batch) (b : UInt8) : Batch :=
  match mapped? tables batch.1 b with
  | none => batch
  | some out => (some out, batch.2.push out)

def step (tables : Tables) (prev : Option UInt8) (input : ByteArray) : Option UInt8 × ByteArray :=
  foldBytes (emit tables) (prev, ByteArray.empty) input

private def prepend (out : ByteArray) (batch : Batch) : Batch :=
  (batch.1, out ++ batch.2)

private theorem emit_prepend (tables : Tables) (out : ByteArray) (batch : Batch) (b : UInt8) :
    emit tables (prepend out batch) b = prepend out (emit tables batch b) := by
  cases h : mapped? tables batch.1 b <;>
    simp only [emit, prepend, h, ← ByteArray.append_toByteArray_singleton, ByteArray.append_assoc]

private theorem resume (tables : Tables) (batch : Batch) (input : ByteArray) :
    foldBytes (emit tables) batch input = prepend batch.2 (step tables batch.1 input) := by
  have aux (bytes : List UInt8) (s : Batch) :
      bytes.foldl (emit tables) (prepend batch.2 s) =
        prepend batch.2 (bytes.foldl (emit tables) s) := by
    induction bytes generalizing s with
    | nil => rfl
    | cons b bs ih => simp only [List.foldl_cons, emit_prepend, ih]
  rw [step, foldBytes_eq_foldl, foldBytes_eq_foldl]
  simpa only [prepend, ByteArray.append_empty] using
    aux input.data.toList (batch.1, ByteArray.empty)

/-- Any read boundary preserves both the emitted bytes and the squeeze state. -/
theorem step_append (tables : Tables) (prev : Option UInt8) (a b : ByteArray) :
    step tables prev (a ++ b) =
      let first := step tables prev a
      let second := step tables first.1 b
      (second.1, first.2 ++ second.2) := by
  rw [step, foldBytes_append]
  exact resume tables (step tables prev a) b

/-- One input chunk never produces more bytes than it consumes. -/
theorem step_size_le (tables : Tables) (prev : Option UInt8) (input : ByteArray) :
    (step tables prev input).2.size ≤ input.size := by
  have aux (bytes : List UInt8) (s : Batch) :
      (bytes.foldl (emit tables) s).2.size ≤ s.2.size + bytes.length := by
    induction bytes generalizing s with
    | nil => simp
    | cons b bs ih =>
      rw [List.foldl_cons, List.length_cons]
      apply Nat.le_trans (ih (emit tables s b))
      unfold emit
      split
      · omega
      · simp only [ByteArray.size_push]
        omega
  rw [step, foldBytes_eq_foldl]
  simpa using aux input.data.toList (prev, ByteArray.empty)

def transducer (tables : Tables) : ByteStreamTransducer (Option UInt8) Unit :=
  { initial := none
    step := step tables
    finish := fun _ => (ByteArray.empty, ()) }

private def sample : Tables :=
  { translation := #[1], deleted := #[false, false, true], squeeze := #[false, true] }

#guard step sample none (ByteArray.mk #[1, 2, 0, 1, 3, 0, 255]) ==
  (some 255, ByteArray.mk #[1, 3, 1, 255])
#guard step sample (some 1) (ByteArray.mk #[2, 0, 1]) == (some 1, ByteArray.empty)
#guard step sample (some 3) ByteArray.empty == (some 3, ByteArray.empty)
#guard step {} none (ByteArray.mk #[0, 0, 255]) == (some 255, ByteArray.mk #[0, 0, 255])

end Lutils.Tr
