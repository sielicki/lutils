-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.ByteUnits
import Lutils.Shared.Tftp.Transfer

namespace Lutils.Tftp

/-- Bound memory per transfer. The limit counts wire bytes, including CR escapes. -/
def capacity : Nat := 64 * ByteUnits.bytesPerMiB

/-- A length in an OACK is a commitment. The final block must end exactly
there. A full last block may still need an empty terminator. -/
def sizeCheck (declared : Option Nat) (used : Nat) (final : Bool) : Bool :=
  used ≤ capacity && match declared with
    | none => true
    | some n => n ≤ capacity && used ≤ n && (!final || used == n)

theorem final_size (n used : Nat) :
    sizeCheck (some n) used true = true ↔ used = n ∧ n ≤ capacity := by
  simp only [sizeCheck, Bool.and_eq_true, decide_eq_true_eq, Bool.not_true,
    Bool.false_or, beq_iff_eq]
  omega

theorem received_bounded (declared : Option Nat) (used : Nat) (final : Bool)
    (h : sizeCheck declared used final = true) : used ≤ capacity := by
  simp only [sizeCheck, Bool.and_eq_true, decide_eq_true_eq] at h
  exact h.1

/-- Every accepted DATA consumes one logical position. This state is kept
apart from the output buffer, so duplicate checks never touch file data. -/
structure Receiver where
  done : Nat := 0
  used : Nat := 0
  pendingCR : Bool := false
  deriving BEq

inductive Response (α : Type) where
  | take (value : α)
  | wait
  | repeatAck
  | reject (reason : Fault)
  deriving BEq

def Receiver.inspect (rx : Receiver) (config : Settings) : Packet → Response ByteArray
  | .data n bytes =>
    match classify config.block rx.done n bytes.size with
    | .duplicate => .repeatAck
    | .oversized => .reject .illegal
    | .ignore => .wait
    | .accept _ => .take bytes
  | .oack _ => if rx.done == 0 then .repeatAck else .wait
  | _ => .reject .illegal

theorem duplicate_never_delivered (config : Settings) (i used : Nat) (pending : Bool)
    (b : ByteArray) (fits : b.size ≤ config.block.val) :
    Receiver.inspect ⟨i + 1, used, pending⟩ config (.data (serial (i + 1)) b) = .repeatAck := by
  simp [Receiver.inspect, duplicate_acked config.block i b.size fits]

def Receiver.advance (rx : Receiver) (mode : Mode) (config : Settings) (b : ByteArray) :
    Except Fault (Receiver × ByteArray × Bool) :=
  let final := isShortBlock config.block b.size
  let used := rx.used + b.size
  if b.size > config.block.val then .error .illegal
  else if sizeCheck config.size used final then
    match fromWire mode rx.pendingCR final b with
    | .error e => .error e
    | .ok (pending, chunk) => .ok (⟨rx.done + 1, used, pending⟩, chunk, final)
  else .error .full

theorem advance_progress (rx next : Receiver) (mode : Mode) (config : Settings)
    (b out : ByteArray) (final : Bool)
    (h : rx.advance mode config b = .ok (next, out, final)) :
    next.done = rx.done + 1 ∧ next.used = rx.used + b.size ∧
      (final = true ↔ b.size < config.block.val) := by
  simp only [Receiver.advance] at h
  split at h
  · contradiction
  by_cases valid : sizeCheck config.size (rx.used + b.size) (isShortBlock config.block b.size) = true
  · rw [ite_eq_left valid] at h
    cases decoded : fromWire mode rx.pendingCR (isShortBlock config.block b.size) b with
    | error e => rw [decoded] at h; contradiction
    | ok result =>
      rcases result with ⟨pending, chunk⟩
      rw [decoded] at h
      cases h
      simp [isShortBlock]
  · rw [ite_eq_right valid] at h
    contradiction

def acknowledge (block : Word) (packet : Packet) : Response Unit :=
  if acknowledges block packet then .take ()
  else match packet with
    | .ack _ | .oack _ => .wait
    | _ => .reject .illegal

theorem old_ack_wait (i : Nat) :
    acknowledge (serial (i + 1)) (.ack (serial i)) = .wait := by
  simp [acknowledge, old_ack_no_progress]

#guard !sizeCheck (some 3) 2 true && sizeCheck (some 3) 2 false
#guard !sizeCheck none (capacity + 1) false

end Lutils.Tftp
