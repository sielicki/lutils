-- SPDX-License-Identifier: Apache-2.0
import Lutils.Compression.Lzo.Instruction

namespace Lutils.Compression.Lzo

/-- An extension writes zero or more 255s as zero bytes, followed by
a nonzero terminal byte. There is no ambiguity at multiples of 255. -/
def extensionParts (n : Nat) : Nat × Nat := ((n - 1) / 255, (n - 1) % 255 + 1)

theorem extension_exact (n : Nat) (h : 0 < n) :
    let (zeros, terminal) := extensionParts n
    255 * zeros + terminal = n ∧ 1 ≤ terminal ∧ terminal ≤ 255 := by
  dsimp [extensionParts]
  omega

private def extension (n : Nat) : ByteArray :=
  let (zeros, terminal) := extensionParts n
  ByteArray.mk ((Array.replicate zeros 0).push terminal.toUInt8)

private def literalHeader (initial : Bool) (n : Nat) : ByteArray :=
  if n = 0 then ByteArray.empty
  else if initial && n ≤ 238 then ⟨#[(17 + n).toUInt8]⟩
  else if n ≤ 18 then ⟨#[(n - 3).toUInt8]⟩
  else ByteArray.mk #[0] ++ extension (n - 18)

private def matchHeader (count : Nat) : ByteArray :=
  if count ≤ 33 then ⟨#[(32 + count - 2).toUInt8]⟩
  else ByteArray.mk #[32] ++ extension (count - 33)

/-- The bottom two bits belong to the following literal run. -/
def offsetValue (distance trailing : Nat) : Nat := 4 * (distance - 1) + trailing

theorem offset_roundtrip (ref : Match) (trailing : Nat)
    (near : 1 ≤ ref.distance ∧ ref.distance ≤ 16384)
    (long : 4 ≤ ref.count) (short : trailing ≤ 3) :
    let off := offsetValue ref.distance trailing
    off < 65536 ∧ mediumMatch (ref.count - 2) off = ref ∧ off % 4 = trailing := by
  cases ref
  simp [mediumMatch, offsetValue] at *
  omega

private def encodeMatch (ref : Match) (tail : Nat) : ByteArray :=
  let offset := offsetValue ref.distance tail
  matchHeader ref.count ++ ByteArray.mk #[offset.toUInt8, (offset / 256).toUInt8]

/-- Delay emitting the match until its following literal count is known.
This eliminates any need to patch previously emitted bytes. -/
private def emit (pending : Option Match) (literals : ByteArray) : ByteArray :=
  match pending with
  | none => literalHeader true literals.size ++ literals
  | some ref =>
    if literals.size ≤ 3 then encodeMatch ref literals.size ++ literals
    else encodeMatch ref 0 ++ literalHeader false literals.size ++ literals

/-- Number of equal leading bytes at two positions, including overlap. -/
private def equalRun (src : ByteArray) (left right : Nat) : Nat → Nat → Nat
  | 0, count => count
  | rest + 1, count =>
    if src[left + count]? == src[right + count]? then equalRun src left right rest (count + 1)
    else count

private theorem equalRun_sound (src : ByteArray) (left right fuel count : Nat) :
    let stop := equalRun src left right fuel count
    count ≤ stop ∧ stop ≤ count + fuel ∧
      ∀ i, count ≤ i → i < stop → src[left + i]? = src[right + i]? := by
  induction fuel generalizing count with
  | zero =>
    rw [equalRun, Nat.add_zero]
    exact ⟨Nat.le_refl _, Nat.le_refl _, fun _ h k => False.elim (Nat.not_lt_of_ge h k)⟩
  | succ fuel ih =>
    rw [equalRun]
    split
    next same =>
      have ⟨lo, hi, agree⟩ := ih (count + 1)
      refine ⟨by omega, by omega, ?_⟩
      intro i lower upper
      by_cases first : i = count
      · subst i
        exact eq_of_beq same
      · exact agree i (by omega) upper
    next => exact ⟨Nat.le_refl _, Nat.le_add_right _ _, fun _ h k => False.elim (Nat.not_lt_of_ge h k)⟩

/-- A dictionary hit is a hint. Never trust a hash without comparing the
corresponding input bytes. -/
def findMatch (src : ByteArray) (i j : Nat) : Option Match :=
  if j < i ∧ i - j ≤ 16384 then
    let count := equalRun src j i (src.size - i) 0
    if 4 ≤ count then some ⟨i - j, count⟩ else none
  else none

theorem findMatch_sound (src : ByteArray) (i j : Nat) (ref : Match)
    (h : findMatch src i j = some ref) :
    1 ≤ ref.distance ∧ ref.distance ≤ 16384 ∧ 4 ≤ ref.count ∧
    i + ref.count ≤ src.size ∧
    ∀ k, k < ref.count → src[i + k - ref.distance]? = src[i + k]? := by
  unfold findMatch at h
  split at h
  next near =>
    dsimp only at h
    split at h
    next long =>
      cases h
      have ⟨_, bound, same⟩ := equalRun_sound src j i (src.size - i) 0
      dsimp only
      refine ⟨by omega, near.2, long, by omega, ?_⟩
      intro k hk
      change src[i + k - (i - j)]? = src[i + k]?
      rw [show i + k - (i - j) = j + k by omega]
      exact same k (Nat.zero_le k) hk
    next => contradiction
  next => contradiction

private def bucket (src : ByteArray) (i : Nat) : Nat :=
  let byteAt := fun j => (src[j]?.getD 0).toNat
  ((byteAt i * 251 + byteAt (i+1)) * 251 + byteAt (i+2)) % 16384

private structure Encoder where
  pending : Option Match := none
  start : Nat := 0
  output : ByteArray := ByteArray.empty

private def Encoder.flush (enc : Encoder) (src : ByteArray) (stop : Nat) : ByteArray :=
  enc.output ++ emit enc.pending (src.extract enc.start stop)

private abbrev Dictionary := Array (Option Nat)

/-- A collision can only lose a compression opportunity. Bytes are always
compared before emitting a match. Each step consumes at least one byte. -/
private def scan (src : ByteArray) : Nat → Nat → Dictionary → Encoder → ByteArray
  | 0, _, _, enc => enc.flush src src.size
  | fuel + 1, i, dictionary, enc =>
    if src.size < i + 4 then enc.flush src src.size
    else
      let key := bucket src i
      let prior := dictionary.getD key none
      let dict := dictionary.setIfInBounds key (some i)
      match prior.bind (findMatch src i) with
      | none => scan src fuel (i + 1) dict enc
      | some ref =>
        let next := i + ref.count
        scan src fuel next dict ⟨some ref, next, enc.flush src i⟩

def encode (src : ByteArray) : ByteArray :=
  scan src src.size 0 (Array.replicate 16384 none) {} ++ ByteArray.mk #[17, 0, 0]

end Lutils.Compression.Lzo
