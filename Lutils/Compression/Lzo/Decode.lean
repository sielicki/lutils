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
    if b = 0 then extend src fuel (acc + extensionStep) else pure (acc + b)

private def lengthField (src : ByteArray) (op radix : Nat) : Parser Nat := fun p =>
  let value := op % radix
  if value = 0 then extend src (src.size - p) (radix - 1) p else some (value, p)

private def copyWithTail (src : ByteArray) (ref : Match) (packed : Nat) : Parser Instruction :=
  Instruction.copy ref <$> takeBytes src (trailingCount packed)

-- The opcode supplies two or three distance bits above the tail field.
private def shortDistanceRadix : Nat := 4
private def nearDistanceRadix : Nat := 8
private def maxNearDistance : Nat := UInt8.size * nearDistanceRadix

/-- The next byte supplies the high bits of a zero-based offset. Adding one
converts it to a backward distance within the selected window. -/
private def distanceFromParts (radix high low : Nat) : Nat := radix * high + low + 1

/-- The same two-byte form represents a near pair or a distant triple. -/
private def shortMatch (src : ByteArray) (op : Nat) (far : Bool) : Parser Instruction := do
  let distance := distanceFromParts shortDistanceRadix (← byte src) (aboveTail op)
  let ref : Match := if far then ⟨maxNearDistance + distance, 3⟩ else ⟨distance, 2⟩
  copyWithTail src ref op

/-- A near opcode packs length minus one above the distance fragment. -/
private def nearCopy (op high : Nat) : Match :=
  let fields := aboveTail op
  let distance := distanceFromParts nearDistanceRadix high (fields % nearDistanceRadix)
  ⟨distance, fields / nearDistanceRadix + 1⟩

#guard nearCopy 0x40 0 == ⟨1, 3⟩ && nearCopy 0xff 255 == ⟨2048, 8⟩
#guard nearCopy 0x5c 1 == nearCopy 0x5f 1 && trailingCount 0x5f == 3

private def nearMatch (src : ByteArray) (op : Nat) : Parser Instruction := do
  copyWithTail src (nearCopy op (← byte src)) op

private def offsetWord (src : ByteArray) : Parser Nat := do
  let lo ← byte src
  return lo + UInt8.size * (← byte src)

private def medium (src : ByteArray) (op : Nat) : Parser Instruction := do
  let len ← lengthField src op mediumTag
  let offset ← offsetWord src
  copyWithTail src (mediumMatch len offset) offset

/-- In the distant form bit 3 selects the upper distance range, leaving
the low three bits for length. The first distance is reserved for EOF. -/
private def distant (src : ByteArray) (op : Nat) : Parser Instruction := do
  let highDistanceBit := 0x08
  let len ← lengthField src op highDistanceBit
  let offset ← offsetWord src
  let base := if op &&& highDistanceBit == 0 then maxMediumDistance else 2 * maxMediumDistance
  let distance := base + aboveTail offset
  if distance == maxMediumDistance then
    guard (len == 1 && offset == 0)
    return .stop
  copyWithTail src ⟨distance, len + matchBias⟩ offset

private def lowOpcode (src : ByteArray) (ctx : Context) (op : Nat) : Parser Instruction :=
  match ctx with
  | .initial | .noLiterals => do
    let n ← lengthField src op distantTag
    Instruction.literals <$> takeBytes src (n + literalBias)
  | .shortRun => shortMatch src op false
  | .longRun => shortMatch src op true

def parseInstruction (src : ByteArray) (ctx : Context) : StateT Nat Option Instruction := do
  let op ← byte src
  if ctx == .initial && op > initialLiteralBias then
    Instruction.literals <$> takeBytes src (op - initialLiteralBias)
  else if op < distantTag then lowOpcode src ctx op
  else if op < mediumTag then distant src op
  else if op < nearTag then medium src op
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
