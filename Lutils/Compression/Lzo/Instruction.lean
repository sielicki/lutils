-- SPDX-License-Identifier: Apache-2.0
import Lutils.Compression.History

namespace Lutils.Compression.Lzo

-- LZO1X opcode boundaries. At the start of a block, opcodes above
-- initialLiteralBias instead give the number of leading literals.
def distantTag : Nat := 0x10
def mediumTag : Nat := 0x20
def nearTag : Nat := 0x40
def initialLiteralBias : Nat := 17

-- Run lengths exclude a fixed prefix. Zero in a length field starts
-- an extension, where each further zero contributes the maximum byte value.
def literalBias : Nat := 3
def matchBias : Nat := 2
def extensionStep : Nat := 255

/-- Two low bits of a copy encode the number of trailing literals. -/
def tailRadix : Nat := 4

/-- A medium copy uses the other fourteen bits for distance minus one. -/
def maxMediumDistance : Nat := 16384

structure Match where
  distance : Nat
  count : Nat
  deriving BEq

/-- Short and near copies put the literal count in the opcode. Medium and
distant copies put it in the offset word. In either case it occupies bits 0–1. -/
def trailingCount (packed : Nat) : Nat := packed % tailRadix

/-- Remove the literal count before interpreting the upper bits of a copy. -/
def aboveTail (packed : Nat) : Nat := packed / tailRadix

/-- Medium offsets store distance minus one so the first code reaches the
immediately preceding byte and the last reaches the full window. -/
def offsetValue (distance trailing : Nat) : Nat := tailRadix * (distance - 1) + trailing

def mediumMatch (len offset : Nat) : Match := ⟨aboveTail offset + 1, len + matchBias⟩

theorem offset_repack (len offset : Nat) :
    offsetValue (mediumMatch len offset).distance (trailingCount offset) = offset ∧
      trailingCount offset < 4 :=
  ⟨Nat.div_add_mod offset tailRadix, Nat.mod_lt offset (by decide : 0 < tailRadix)⟩

/-- The four contexts in which the low opcodes have distinct meanings.
Only the distinction between zero, one to three, and four or more
preceding literals survives an instruction boundary. -/
inductive Context where
  | initial | noLiterals | shortRun | longRun
  deriving BEq

def contextAfter (n : Nat) : Context :=
  if n = 0 then .noLiterals else if n < tailRadix then .shortRun else .longRun

theorem short_context (n : Nat) : contextAfter n = .shortRun ↔ 1 ≤ n ∧ n ≤ 3 := by
  unfold contextAfter tailRadix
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
    exact ⟨exactSize, by omega⟩
  next => contradiction

end Lutils.Compression.Lzo
