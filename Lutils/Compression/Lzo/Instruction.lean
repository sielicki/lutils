-- SPDX-License-Identifier: Apache-2.0
import Lutils.Compression.History

namespace Lutils.Compression.Lzo

structure Match where
  distance : Nat
  count : Nat
  deriving BEq

def mediumMatch (len offset : Nat) : Match := ⟨offset / 4 + 1, len + 2⟩

/-- The four contexts in which the low opcodes have distinct meanings.
Only the distinction between zero, one to three, and four or more
preceding literals survives an instruction boundary. -/
inductive Context where
  | initial | noLiterals | shortRun | longRun
  deriving BEq

def contextAfter (n : Nat) : Context :=
  if n = 0 then .noLiterals else if n < 4 then .shortRun else .longRun

theorem short_context (n : Nat) : contextAfter n = .shortRun ↔ 1 ≤ n ∧ n ≤ 3 := by
  unfold contextAfter
  split
  · simp_all
  · split <;> simp <;> omega

/-- Trailing literals are part of the copy instruction on the wire.
A stop marker has no distance and cannot be mistaken for a copy. -/
inductive Instruction where
  | literals (bytes : ByteArray)
  | copy (ref : Match) (tail : ByteArray)
  | stop
  deriving BEq

def Instruction.context : Instruction → Context
  | .literals bytes => contextAfter bytes.size
  | .copy _ tail => contextAfter tail.size
  | .stop => .initial

def Instruction.length : Instruction → Nat
  | .literals bytes => bytes.size
  | .copy ref tail => ref.count + tail.size
  | .stop => 0

/-- Interpret one instruction. The distance is checked once, then carried
as evidence for every byte in the overlapping copy. -/
def Instruction.apply (out : ByteArray) : Instruction → Option ByteArray
  | .literals bytes => some (out ++ bytes)
  | .copy ref tail =>
    if h : 0 < ref.distance ∧ ref.distance ≤ out.size then
      some (copyMatch ref.distance h.1 ref.count out h.2 ++ tail)
    else none
  | .stop => some out

theorem copy_valid (ref : Match) (out tail : ByteArray) :
    (Instruction.apply out (.copy ref tail)).isSome = true ↔
      0 < ref.distance ∧ ref.distance ≤ out.size := by
  rw [Instruction.apply]
  split <;> simp_all

theorem instruction_size (ins : Instruction) (out next : ByteArray)
    (h : ins.apply out = some next) : next.size = out.size + ins.length := by
  cases ins with
  | stop => cases h; rfl
  | literals bytes => cases h; exact ByteArray.size_append
  | copy ref tail =>
    rw [Instruction.apply] at h
    split at h
    · cases h
      simp only [ByteArray.size_append, copyMatch_size, Nat.add_assoc, Instruction.length]
    · contradiction

def step (limit : Nat) (out : ByteArray) (ins : Instruction) : Option ByteArray :=
  if out.size + ins.length ≤ limit then ins.apply out else none

theorem step_bounded (limit : Nat) (ins : Instruction) (out next : ByteArray)
    (h : step limit out ins = some next) :
    next.size = out.size + ins.length ∧ next.size ≤ limit := by
  unfold step at h
  split at h
  next bound =>
    have exactSize := instruction_size ins out next h
    exact ⟨exactSize, exactSize.le.trans bound⟩
  next => contradiction

end Lutils.Compression.Lzo
