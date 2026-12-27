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
  rw [step, foldBytes_eq_foldl, foldBytes_eq_foldl]
  simpa only [prepend, ByteArray.append_empty] using
    List.foldl_hom (prepend batch.2) (g₁ := emit tables) (g₂ := emit tables)
      (l := input.data.toList) (init := (batch.1, ByteArray.empty)) (emit_prepend tables batch.2)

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
  refine foldBytes_invariant (emit tables) (prev, ByteArray.empty) input
    (fun n s => s.2.size ≤ n) (by simp) ?_
  intro n s b bound
  unfold emit
  split
  · exact Nat.le_succ_of_le bound
  · simp only [ByteArray.size_push]
    exact Nat.succ_le_succ bound

/-- The squeeze state remembers the last emitted byte, even across chunks with no output. -/
theorem step_prev (tables : Tables) (prev : Option UInt8) (input : ByteArray) :
    (step tables prev input).1 = (step tables prev input).2.data.back?.or prev := by
  refine foldBytes_invariant (emit tables) (prev, ByteArray.empty) input
    (fun _ s => s.1 = s.2.data.back?.or prev) rfl ?_
  intro _ s b last
  unfold emit
  cases mapped? tables s.1 b with
  | none => exact last
  | some out => simp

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

#guard (let (prev, first) := step sample none (ByteArray.mk #[0, 2])
        let (next, middle) := step sample prev (ByteArray.mk #[2, 1, 0])
        first == ByteArray.mk #[1] && middle.isEmpty &&
          step sample next (ByteArray.mk #[1, 3]) == (some 3, ByteArray.mk #[3]))

end Lutils.Tr
