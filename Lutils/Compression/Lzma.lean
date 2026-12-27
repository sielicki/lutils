-- SPDX-License-Identifier: Apache-2.0
/- LZMA-alone and the LZMA2 streams carried by XZ blocks. -/
import Lutils.Compression.LzmaEncoder

namespace Lutils.Compression
namespace Lzma

private def word (input : ByteArray) (offset count : Nat) (little : Bool := false) :
    Except String Nat := do
  if offset + count > input.size then throw "truncated LZMA header"
  let mut n := 0
  for i in [:count] do
    let j := if little then count - 1 - i else i
    let some b := input[offset + j]? | throw "truncated LZMA header"
    n := n * 256 + b.toNat
  return n

private structure Properties where
  lc : Nat
  lp : Nat
  pb : Nat

private def properties (value : Nat) (chunked : Bool) : Except String Properties := do
  let lc := value % 9
  let lp := value / 9 % 5
  if value ≥ 225 || (chunked && lc + lp > 4) then throw "invalid LZMA properties"
  return ⟨lc, lp, value / 45⟩

/-- A fresh interval is required even for chunks that reuse the probability models. -/
private structure Cursor where
  input : ByteArray
  pos : Nat
  stop : Nat
  code : Nat
  width : Nat := 0xffffffff
  probs : Array Nat

private abbrev Bits := StateT Cursor (Except String)

private def normalize (s : Cursor) : Except String Cursor := do
  if s.code ≥ s.width then throw "invalid LZMA interval"
  if s.width ≥ 0x1000000 then return s
  if s.pos ≥ s.stop then throw "truncated LZMA stream"
  let some b := s.input[s.pos]? | throw "truncated LZMA stream"
  return { s with pos := s.pos + 1, code := s.code * 256 + b.toNat, width := s.width * 256 }

private def adapt (p digit : Nat) : Nat :=
  if digit = 0 then p + (2048 - p) / 32 else p - p / 32

/-- Starting at 1024, neither branch of the probability model can disappear. -/
private theorem adapt_bounds (p digit : Nat) (lo : 31 ≤ p) (hi : p ≤ 2017) :
    31 ≤ adapt p digit ∧ adapt p digit ≤ 2017 := by
  unfold adapt
  split <;> omega

private def bit (index : Nat) : Bits Nat := fun s => do
  if h : index < s.probs.size then
    let p := s.probs[index]
    let cut := s.width / 2048 * p
    let digit := if s.code < cut then 0 else 1
    let code := if digit = 0 then s.code else s.code - cut
    let width := if digit = 0 then cut else s.width - cut
    let probs := s.probs.set index (adapt p digit) h
    return (digit, ← normalize { s with code, width, probs })
  else throw "invalid LZMA model"

private def direct : Bits Nat := fun s => do
  let width := s.width / 2
  let digit := if s.code < width then 0 else 1
  return (digit, ← normalize { s with width, code := s.code - digit * width })

private def tree (base depth : Nat) (lsbFirst : Bool := false) : Bits Nat := do
  let mut node := 1
  let mut value := 0
  for i in [:depth] do
    let digit ← bit (base + node)
    node := 2 * node + digit
    if lsbFirst then value := value + (digit <<< i)
  return if lsbFirst then value else node - (1 <<< depth)

-- The first 432 probabilities select the symbol (two 12×16 and four 12-entry
-- tables). Each length decoder uses two choices, 16 low and mid trees, and a
-- high tree. Distances use four slot trees, short suffixes and an alignment tree.
private def lengthBase := 432
private def repLengthBase := lengthBase + 514
private def slotBase := repLengthBase + 514
private def suffixBase := slotBase + 4 * 64
private def alignBase := suffixBase + 128
private def literalBase := alignBase + 16

private def matchLength (base pos : Nat) : Bits Nat := do
  if (← bit base) == 0 then return 2 + (← tree (base + 2 + pos * 8) 3)
  if (← bit (base + 1)) == 0 then return 10 + (← tree (base + 130 + pos * 8) 3)
  return 18 + (← tree (base + 258) 8)

/-- Distances on the wire are zero-based, with all ones reserved for the marker. -/
private def distanceCode (len : Nat) : Bits Nat := do
  let slot ← tree (slotBase + 64 * min 3 (len - 2)) 6
  if slot < 4 then return slot
  let count := slot / 2 - 1
  let base := (2 + slot % 2) <<< count
  if slot < 14 then return base + (← tree (suffixBase + base) count true)
  let mut high := 0
  for _ in [:count - 4] do high := high * 2 + (← direct)
  return base + high * 16 + (← tree alignBase 4 true)

/-- Keep one-based distances so that a copy always starts at size - first. -/
private structure Machine where
  state : Nat := 0
  first : Nat := 1
  second : Nat := 1
  third : Nat := 1
  fourth : Nat := 1

private def literal (props : Properties) (pos prev prediction : Nat) (matched : Bool) :
    Bits UInt8 := do
  let ctx := ((pos % (1 <<< props.lp)) <<< props.lc) + (prev >>> (8 - props.lc))
  let base := literalBase + 768 * ctx
  let mut predict := matched
  let mut node := 1
  for i in [:8] do
    let expected := (prediction >>> (7 - i)) % 2
    let extra := if predict then (1 + expected) * 256 else 0
    let digit ← bit (base + extra + node)
    node := 2 * node + digit
    if digit != expected then predict := false
  return (node - 256).toUInt8

private inductive Symbol where
  | byte (b : UInt8)
  | copy (len : Nat) (next : Machine)
  | marker

private def repeated (m : Machine) (pos : Nat) : Bits Symbol := do
  let mut next := m
  if (← bit (396 + m.state)) == 0 then
    if (← bit (192 + 16 * m.state + pos)) == 0 then
      return .copy 1 { m with state := if m.state < 7 then 9 else 11 }
  else if (← bit (408 + m.state)) == 0 then
    next := { m with first := m.second, second := m.first }
  else if (← bit (420 + m.state)) == 0 then
    next := { m with first := m.third, second := m.first, third := m.second }
  else
    next := { m with first := m.fourth, second := m.first, third := m.second, fourth := m.third }
  let len ← matchLength repLengthBase pos
  return .copy len { next with state := if m.state < 7 then 8 else 11 }

private def symbol (props : Properties) (m : Machine) (pos : Nat) (out : ByteArray) :
    Bits Symbol := do
  let ps := pos % (1 <<< props.pb)
  if (← bit (16 * m.state + ps)) == 0 then
    let prev : UInt8 := if pos = 0 then 0 else (out[out.size - 1]?).getD 0
    let predicted : UInt8 := if m.state < 7 then 0 else (out[out.size - m.first]?).getD 0
    return .byte (← literal props pos prev.toNat predicted.toNat (m.state ≥ 7))
  if (← bit (384 + m.state)) != 0 then return ← repeated m ps
  let len ← matchLength lengthBase ps
  let dist ← distanceCode len
  if dist == 0xffffffff then return .marker
  return .copy len ⟨if m.state < 7 then 7 else 10, dist + 1, m.first, m.second, m.third⟩

/-- Copy from the growing output so a match may overlap its own source.
The length witness also gives the bound for the next source byte. -/
private def copyMatch (dist : Nat) (positive : 0 < dist) (n : Nat) (out : ByteArray)
    (available : dist ≤ out.size) : { buf : ByteArray // buf.size = out.size + n } :=
  match n with
  | 0 => ⟨out, rfl⟩
  | k + 1 =>
    let next := out.push (out[out.size - dist]'(by omega))
    have size : next.size = out.size + 1 := by simp [next]
    let more := copyMatch dist positive k next (by omega)
    ⟨more.val, by rw [more.property, size]; omega⟩

private structure Models where
  props : Properties
  probs : Array Nat
  machine : Machine := {}

private def fresh (props : Properties) : Models :=
  { props, probs := Array.replicate (literalBase + (768 <<< (props.lc + props.lp))) 1024 }

private def decodeRange (input : ByteArray) (start stop dictSize resetAt : Nat)
    (initial : ByteArray) (models : Models) (expected : Option Nat) (chunked : Bool) :
    Except String (ByteArray × Models) := do
  if start + 5 > stop || stop > input.size then throw "truncated LZMA stream"
  -- Reading five bytes as a single number checks the leading zero as well.
  let code ← word input start 5
  if code ≥ 0xffffffff then throw "invalid LZMA initial code"
  let props := models.props
  let mut cursor : Cursor := { input, pos := start + 5, stop, code, probs := models.probs }
  let mut machine := models.machine
  let mut out := initial
  -- Every symbol either reads a byte or strictly shrinks the 32-bit interval.
  -- With a declared size each nonterminal symbol also writes at least one byte.
  let budget := match expected with
    | some goal => goal - initial.size + 1
    | none => (stop - start) * 0x100000000
  for _ in [:budget] do
    if expected == some out.size && cursor.code == 0 then
      if cursor.pos != stop then throw "trailing LZMA data"
      return (out, { props, probs := cursor.probs, machine })
    let pos := out.size - resetAt
    let (item, after) ← (symbol props machine pos out).run cursor
    cursor := after
    match item with
    | .marker =>
      if chunked || cursor.code != 0 || cursor.pos != stop ||
          expected.any (· != out.size) then throw "invalid LZMA end marker"
      return (out, { props, probs := cursor.probs, machine })
    | .byte b =>
      if expected == some out.size then throw "LZMA output exceeds declared size"
      out := out.push b
      let s := machine.state
      machine := { machine with state := if s < 4 then 0 else if s < 10 then s - 3 else s - 6 }
    | .copy len next =>
      if expected.any (fun n => n < out.size + len) then throw "LZMA match exceeds declared size"
      if h : 0 < next.first ∧ next.first ≤ pos ∧ next.first ≤ dictSize then
        out := (copyMatch next.first h.1 len out (Nat.le_trans h.2.1 (Nat.sub_le ..))).val
        machine := next
      else throw "invalid LZMA match distance"
  throw "incomplete LZMA stream"

/-- LZMA-alone stores the dictionary and optional uncompressed size little-endian. -/
private def alone (input : ByteArray) : Except String ByteArray := do
  let props ← properties (← word input 0 1) false
  let dictSize := max 4096 (← word input 1 4 true)
  let size ← word input 5 8 true
  let expected := if size == 0xffffffffffffffff then none else some size
  let (out, _) ← decodeRange input 13 input.size dictSize 0 .empty (fresh props) expected false
  return out

private def chunks (input : ByteArray) (offset dictSize : Nat) :
    Except String (ByteArray × Nat) := do
  let mut pos := offset
  let mut out := ByteArray.empty
  let mut resetAt := 0
  let mut models : Option Models := none
  for _ in [:input.size - offset] do
    let control ← word input pos 1
    pos := pos + 1
    if control == 0 then return (out, pos)
    if control == 1 || control ≥ 0xe0 then
      resetAt := out.size
      models := none
    else if out.size == 0 then throw "missing LZMA2 dictionary reset"
    let low ← word input pos 2
    pos := pos + 2
    if control ≤ 2 then
      let count := low + 1
      if pos + count > input.size then throw "truncated uncompressed LZMA2 chunk"
      out := input.copySlice pos out out.size count false
      pos := pos + count
    else
      if control < 0x80 then throw "invalid LZMA2 control"
      let unpacked := (control % 32) * 65536 + low + 1
      let packed := (← word input pos 2) + 1
      pos := pos + 2
      if control ≥ 0xc0 then
        let props ← properties (← word input pos 1) true
        models := some (fresh props)
        pos := pos + 1
      let some prior := models | throw "missing LZMA2 properties"
      let active := if control ≥ 0xa0 && control < 0xc0 then fresh prior.props else prior
      let goal := out.size + unpacked
      let (bytes, next) ← decodeRange input pos (pos + packed) dictSize resetAt out active
        (some goal) true
      out := bytes
      models := some next
      pos := pos + packed
  throw "missing LZMA2 end marker"

end Lzma

/-- Decode one LZMA-alone stream, checking its declared length or required end marker. -/
def lzmaDecode (input : ByteArray) : Except String ByteArray :=
  Lzma.alone input

/-- Decode one XZ block's LZMA2 payload. Return the offset after its end marker. -/
def lzma2Decode (input : ByteArray) (offset dictionarySize : Nat) :
    Except String (ByteArray × Nat) :=
  Lzma.chunks input offset dictionarySize

-- An empty LZMA-alone stream with an unknown size and explicit end marker.
#guard (lzmaDecode ⟨#[0x5d, 0, 0, 128, 0, 255, 255, 255, 255, 255, 255, 255, 255,
  0, 131, 255, 251, 255, 255, 192, 0, 0, 0]⟩).toOption == some ByteArray.empty
#guard (lzmaEncode "abcabcabc\x00".toUTF8 >>= lzmaDecode).toOption == some "abcabcabc\x00".toUTF8

-- One zero literal followed by a four-byte repeat at distance one.
#guard (lzma2Decode ⟨#[0xe0, 0, 4, 0, 6, 0x5d, 0, 0, 0x68, 0xfe, 0x5c, 0, 0, 0]⟩ 0 4096).toOption ==
  some (ByteArray.mk #[0, 0, 0, 0, 0], 14)
#guard (lzma2Decode ⟨#[0xe0, 0, 3, 0, 6, 0x5d, 0, 0, 0x68, 0xfe, 0x5c, 0, 0, 0]⟩ 0 4096).toOption.isNone
#guard (lzma2Decode ⟨#[99, 1, 0, 1, 97, 98, 2, 0, 0, 99, 0, 255]⟩ 1 4096).toOption ==
  some ("abc".toUTF8, 11)
#guard (lzma2Decode ⟨#[2, 0, 0, 97, 0]⟩ 0 4096).toOption.isNone
#guard (lzma2Decode ⟨#[1, 0, 2, 97]⟩ 0 4096).toOption.isNone

end Lutils.Compression
