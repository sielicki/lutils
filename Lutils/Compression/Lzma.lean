-- SPDX-License-Identifier: Apache-2.0
import Lutils.Compression.History
/- LZMA-alone and the LZMA2 streams carried by XZ blocks. -/
import Lutils.Compression.LzmaEncoder
import Lutils.Compression.LzmaModel

namespace Lutils.Compression
namespace Lzma
open LzmaModel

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

-- The properties byte encodes (pb * 5 + lp) * 9 + lc.
private def lcCount := 9
private def lpCount := 5
private def pbCount := 5
private def maxChunkContextBits := 4

private def properties (value : Nat) (chunked : Bool) : Except String Properties := do
  let lc := value % lcCount
  let lp := value / lcCount % lpCount
  let pb := value / (lcCount * lpCount)
  if pb ≥ pbCount || (chunked && lc + lp > maxChunkContextBits) then throw "invalid LZMA properties"
  return ⟨lc, lp, pb⟩

/-- A fresh interval is required even for chunks that reuse the probability models. -/
private structure Cursor where
  input : ByteArray
  pos : Nat
  stop : Nat
  code : Nat
  width : Nat := initialRange
  probs : Array Nat

private abbrev Bits := StateT Cursor (Except String)

private def normalize (s : Cursor) : Except String Cursor := do
  if s.code ≥ s.width then throw "invalid LZMA interval"
  if s.width ≥ normalizationLimit then return s
  if s.pos ≥ s.stop then throw "truncated LZMA stream"
  let some b := s.input[s.pos]? | throw "truncated LZMA stream"
  return { s with pos := s.pos + 1, code := s.code * 256 + b.toNat, width := s.width * 256 }

private def bit (index : Nat) : Bits Nat := fun s => do
  if h : index < s.probs.size then
    let p := s.probs[index]
    let cut := s.width / probabilityScale * p
    let digit := if s.code < cut then 0 else 1
    let code := if digit = 0 then s.code else s.code - cut
    let width := if digit = 0 then cut else s.width - cut
    let probs := s.probs.set index (adapt p (digit != 0)) h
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
private def states := 12
private def positions := 16
private def shortRepBase := states * positions
private def isRepBase := shortRepBase + states * positions
private def repG0Base := isRepBase + states
private def repG1Base := repG0Base + states
private def repG2Base := repG1Base + states
private def lengthBase := repG2Base + states
private def midTree := 2 + positions * 8
private def highTree := midTree + positions * 8
private def lengthTreeSize := highTree + 256
private def repLengthBase := lengthBase + lengthTreeSize
private def slotBase := repLengthBase + lengthTreeSize
private def suffixBase := slotBase + distanceContexts * slotsPerTree
-- The short suffix trees are indexed by the base of each slot.
private def alignBase := suffixBase + distanceBase firstDirectSlot
private def literalBase := alignBase + 2 ^ alignmentBits

private def matchLength (base pos : Nat) : Bits Nat := do
  if (← bit base) == 0 then return minLength + (← tree (base + 2 + pos * 8) 3)
  if (← bit (base + 1)) == 0 then return middleLength + (← tree (base + midTree + pos * 8) 3)
  return highLength + (← tree (base + highTree) 8)

private def distanceSuffix (slot base : Nat) : Bits Nat := do
  if slot < firstDirectSlot then return ← tree (suffixBase + base) (suffixBits slot) true
  let mut high := 0
  for _ in [:directBits slot] do high := high * 2 + (← direct)
  let low ← tree alignBase alignmentBits true
  return (high <<< alignmentBits) + low

/-- Distances on the wire are zero-based, with all ones reserved for the marker. -/
private def distanceCode (len : Nat) : Bits Nat := do
  let slot ← tree (slotBase + slotTreeOffset len) slotBits
  let base := distanceBase slot
  if slot < firstSuffixSlot then return base
  return base + (← distanceSuffix slot base)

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
  let base := literalBase + literalTreeSize * ctx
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
  if (← bit (repG0Base + m.state)) == 0 then
    if (← bit (shortRepBase + positions * m.state + pos)) == 0 then
      return .copy 1 { m with state := if m.state < 7 then 9 else 11 }
  else if (← bit (repG1Base + m.state)) == 0 then
    next := { m with first := m.second, second := m.first }
  else if (← bit (repG2Base + m.state)) == 0 then
    next := { m with first := m.third, second := m.first, third := m.second }
  else
    next := { m with first := m.fourth, second := m.first, third := m.second, fourth := m.third }
  let len ← matchLength repLengthBase pos
  return .copy len { next with state := if m.state < 7 then 8 else 11 }

private def symbol (props : Properties) (m : Machine) (pos : Nat) (out : ByteArray) :
    Bits Symbol := do
  let ps := pos % (1 <<< props.pb)
  if (← bit (positions * m.state + ps)) == 0 then
    let prev : UInt8 := if pos = 0 then 0 else (out[out.size - 1]?).getD 0
    let predicted : UInt8 := if m.state < 7 then 0 else (out[out.size - m.first]?).getD 0
    return .byte (← literal props pos prev.toNat predicted.toNat (m.state ≥ 7))
  if (← bit (isRepBase + m.state)) != 0 then return ← repeated m ps
  let len ← matchLength lengthBase ps
  let dist ← distanceCode len
  if dist == endDistanceCode then return .marker
  return .copy len ⟨if m.state < 7 then 7 else 10, dist + 1, m.first, m.second, m.third⟩

private structure Models where
  props : Properties
  probs : Array Nat
  machine : Machine := {}

private def fresh (props : Properties) : Models :=
  let count := literalBase + (literalTreeSize <<< (props.lc + props.lp))
  { props, probs := Array.replicate count initialProbability }

private def decodeRange (input : ByteArray) (start stop dictSize resetAt : Nat)
    (initial : ByteArray) (models : Models) (expected : Option Nat) (chunked : Bool) :
    Except String (ByteArray × Models) := do
  if start + rangeBytes > stop || stop > input.size then throw "truncated LZMA stream"
  -- Reading five bytes as a single number checks the leading zero as well.
  let code ← word input start rangeBytes
  if code ≥ initialRange then throw "invalid LZMA initial code"
  let props := models.props
  let mut cursor : Cursor := { input, pos := start + rangeBytes, stop, code, probs := models.probs }
  let mut machine := models.machine
  let mut out := initial
  -- Every symbol either reads a byte or strictly shrinks the 32-bit interval.
  -- With a declared size each nonterminal symbol also writes at least one byte.
  let budget := match expected with
    | some goal => goal - initial.size + 1
    | none => (stop - start) * (initialRange + 1)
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
        out := copyMatch next.first h.1 len out (Nat.le_trans h.2.1 (Nat.sub_le ..))
        machine := next
      else throw "invalid LZMA match distance"
  throw "incomplete LZMA stream"

private def minDictionary := 4096
private def unknownSize := 0xffffffffffffffff
private def aloneHeaderBytes := 13

/-- LZMA-alone stores the dictionary and optional uncompressed size little-endian. -/
private def alone (input : ByteArray) : Except String ByteArray := do
  let props ← properties (← word input 0 1) false
  let dictSize := max minDictionary (← word input 1 4 true)
  let size ← word input 5 8 true
  let expected := if size == unknownSize then none else some size
  let (out, _) ← decodeRange input aloneHeaderBytes input.size dictSize 0 .empty (fresh props)
    expected false
  return out

private def sizeFieldBytes := 2
private def sizeHighBits := 5

/-- LZMA2 stores sizes minus one. Compressed chunks extend the unpacked
size with five high bits from the control byte. Other sizes use just the word. -/
private def chunkSize (low : Nat) (control : UInt8 := 0) : Nat :=
  let high := control.toNat % (2 ^ sizeHighBits)
  high * UInt16.size + low + 1

#guard chunkSize 0 == 1 && chunkSize 65535 == 65536
#guard chunkSize 0 0xe1 == 65537 && chunkSize 65535 0xff == 2097152

private def chunks (input : ByteArray) (offset dictSize : Nat) :
    Except String (ByteArray × Nat) := do
  let mut pos := offset
  let mut out := ByteArray.empty
  let mut resetAt := 0
  let mut models : Option Models := none
  for _ in [:input.size - offset] do
    let some control := input[pos]? | throw "truncated LZMA header"
    pos := pos + 1
    if control == endMarker then return (out, pos)
    if control == storedReset || control ≥ compressedReset then
      resetAt := out.size
      models := none
    else if out.size == 0 then throw "missing LZMA2 dictionary reset"
    let low ← word input pos sizeFieldBytes
    pos := pos + sizeFieldBytes
    if control ≤ storedContinue then
      let count := chunkSize low
      if pos + count > input.size then throw "truncated uncompressed LZMA2 chunk"
      out := input.copySlice pos out out.size count false
      pos := pos + count
    else
      if control < compressed then throw "invalid LZMA2 control"
      let unpacked := chunkSize low control
      let packed := chunkSize (← word input pos sizeFieldBytes)
      pos := pos + sizeFieldBytes
      if control ≥ resetProperties then
        let props ← properties (← word input pos 1) true
        models := some (fresh props)
        pos := pos + 1
      let some prior := models | throw "missing LZMA2 properties"
      let active :=
        if control ≥ resetState && control < resetProperties then fresh prior.props else prior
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
