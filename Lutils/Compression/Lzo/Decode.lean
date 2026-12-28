-- SPDX-License-Identifier: Apache-2.0
import Lutils.Compression.Lzo.Instruction

/- LZO1X version zero as used by lzop. The dictionary resets at each
block. See https://docs.kernel.org/staging/lzo.html for the opcode table. -/
namespace Lutils.Compression.Lzo

/-- A parser consumes a prefix at the given offset or fails without output. -/
private abbrev Parser := StateT Nat Option

private def byte (src : ByteArray) : Parser Nat := fun p =>
  src[p]?.map fun b => (b.toNat, p + 1)

private def takeBytes (src : ByteArray) (count : Nat) : Parser ByteArray := fun p =>
  if p + count ≤ src.size then some (src.extract p (p + count), p + count) else none

/-- An extension ends at the first nonzero byte. Each preceding zero
adds 255. Never recurse beyond the remaining input. -/
private def extend (src : ByteArray) : Nat → Nat → Parser Nat
  | 0, _ => fun _ => none
  | fuel + 1, acc => do
    let b ← byte src
    if b = 0 then extend src fuel (acc + 255) else pure (acc + b)

private def lengthField (src : ByteArray) (value mask : Nat) : Parser Nat := fun p =>
  if value = 0 then extend src (src.size - p) mask p else some (value, p)

private def copyWithTail (src : ByteArray) (ref : Match) (tail : Nat) : Parser Instruction :=
  Instruction.copy ref <$> takeBytes src tail

/-- The same two-byte form represents a near pair or a distant triple. -/
private def shortMatch (src : ByteArray) (op : Nat) (far : Bool) : Parser Instruction := do
  let offset := 4 * (← byte src) + op / 4
  let ref : Match := if far then ⟨offset + 2049, 3⟩ else ⟨offset + 1, 2⟩
  copyWithTail src ref (op % 4)

private def nearMatch (src : ByteArray) (op : Nat) : Parser Instruction := do
  let distance := 8 * (← byte src) + op / 4 % 8 + 1
  copyWithTail src ⟨distance, op / 32 + 1⟩ (op % 4)

private def offsetWord (src : ByteArray) : Parser Nat := do
  let lo ← byte src
  return lo + 256 * (← byte src)

def mediumMatch (len offset : Nat) : Match := ⟨offset / 4 + 1, len + 2⟩

private def medium (src : ByteArray) (op : Nat) : Parser Instruction := do
  let len ← lengthField src (op % 32) 31
  let offset ← offsetWord src
  copyWithTail src (mediumMatch len offset) (offset % 4)

private def distant (src : ByteArray) (op : Nat) : Parser Instruction := do
  let len ← lengthField src (op % 8) 7
  let offset ← offsetWord src
  if op < 24 && offset / 4 == 0 then
    guard (len == 1 && offset == 0)
    return .stop
  let base := if op < 24 then 16384 else 32768
  copyWithTail src ⟨base + offset / 4, len + 2⟩ (offset % 4)

private def lowOpcode (src : ByteArray) (ctx : Context) (op : Nat) : Parser Instruction :=
  match ctx with
  | .initial | .noLiterals => do
    let n ← lengthField src op 15
    Instruction.literals <$> takeBytes src (n + 3)
  | .shortRun => shortMatch src op false
  | .longRun => shortMatch src op true

def parseInstruction (src : ByteArray) (ctx : Context) : StateT Nat Option Instruction := do
  let op ← byte src
  if ctx == .initial && op > 17 then Instruction.literals <$> takeBytes src (op - 17)
  else if op < 16 then lowOpcode src ctx op
  else if op < 32 then distant src op
  else if op < 64 then medium src op
  else nearMatch src op

/-- Consume instructions one at a time without constructing a list or
retaining intermediate histories. Every instruction consumes an opcode. -/
private def run (src : ByteArray) (limit : Nat) :
    Nat → Context → Nat → ByteArray → Option ByteArray
  | 0, _, _, _ => none
  | fuel + 1, ctx, pos, out =>
    match parseInstruction src ctx pos with
    | none => none
    | some (.stop, next) => if next = src.size then some out else none
    | some (ins, next) =>
      match step limit out ins with
      | none => none
      | some bytes => run src limit fuel ins.context next bytes

def decode (src : ByteArray) (expected : Nat) : Except String ByteArray :=
  match run src expected src.size .initial 0 ByteArray.empty with
  | some out => if out.size = expected then .ok out else .error "LZO1X size mismatch"
  | none => .error "invalid LZO1X block"

theorem decoded_size (src out : ByteArray) (expected : Nat)
    (h : decode src expected = .ok out) : out.size = expected := by
  unfold decode at h
  split at h
  · split at h
    · cases h
      assumption
    · contradiction
  · contradiction

#guard (decode ⟨#[18, 65, 32, 7, 0, 0, 17, 0, 0]⟩ 41).toOption ==
  some (ByteArray.mk (Array.replicate 41 65))
#guard (decode ⟨#[18, 65, 32, 7, 0, 0, 17, 0, 0]⟩ 40).toOption.isNone
#guard (decode ⟨#[18, 65, 64, 0, 17, 0, 0]⟩ 4).toOption == some "AAAA".toUTF8
#guard (decode ⟨#[18, 65, 68, 0, 17, 0, 0]⟩ 4).toOption.isNone
#guard (decode ⟨#[17, 0, 0, 0]⟩ 0).toOption.isNone

end Lutils.Compression.Lzo
