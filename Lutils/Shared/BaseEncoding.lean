-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Alphabet
import Lutils.Shared.Common
import Lutils.Shared.RoundUp

namespace Lutils.BaseEncoding

/-- The power-of-two alphabets exposed by `basenc`. -/
inductive Codec where
  | base64 | base64url | base32 | base32hex | base16 | base2msbf | base2lsbf
  deriving BEq, DecidableEq

/-- Bits represented by one output digit. -/
def Codec.width : Codec → Nat
  | .base64 | .base64url => 6
  | .base32 | .base32hex => 5
  | .base16 => 4
  | .base2msbf | .base2lsbf => 1

private abbrev bitsPerByte := 8
private abbrev base64BlockBytes := 3
private abbrev base64BlockDigits := 4
private abbrev base32BlockBytes := 5
private abbrev base32BlockDigits := 8

/-- The padded output quantum in digits; one means no padding. -/
def Codec.quantum : Codec → Nat
  | .base64 | .base64url => base64BlockDigits
  | .base32 | .base32hex => base32BlockDigits
  | .base16 | .base2msbf | .base2lsbf => 1

/-- Input bytes in one complete encoding block. -/
def Codec.inputQuantum : Codec → Nat
  | .base64 | .base64url => base64BlockBytes
  | .base32 | .base32hex => base32BlockBytes
  | .base16 | .base2msbf | .base2lsbf => 1

theorem Codec.inputQuantum_pos (codec : Codec) : 0 < codec.inputQuantum := by
  cases codec <;> decide

theorem Codec.width_pos (codec : Codec) : 0 < codec.width := by
  cases codec <;> decide

theorem Codec.quantum_pos (codec : Codec) : 0 < codec.quantum := by
  cases codec <;> decide

/-- A fixed-size alphabet; malformed alphabet lengths cannot be constructed. -/
structure Alphabet (width : Nat) where
  symbols : Vector UInt8 (2 ^ width)

private def alphabet (codec : Codec) : Alphabet codec.width :=
  match codec with
  | .base64 => ⟨alphabet% "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"⟩
  | .base64url => ⟨alphabet% "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"⟩
  | .base32 => ⟨alphabet% "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"⟩
  | .base32hex => ⟨alphabet% "0123456789ABCDEFGHIJKLMNOPQRSTUV"⟩
  | .base16 => ⟨alphabet% "0123456789ABCDEF"⟩
  | .base2msbf | .base2lsbf => ⟨alphabet% "01"⟩

/-- The decoder can distinguish every digit of each power-of-two alphabet. -/
theorem alphabet_nodup (codec : Codec) : (alphabet codec).symbols.toList.Nodup := by
  cases codec <;> decide

/-- error: duplicate encoding digit 'A' -/
#guard_msgs in
example : Vector UInt8 2 := alphabet% "AA"

/-- error: expected visible ASCII digits in encoding alphabet -/
#guard_msgs in
example : Vector UInt8 2 := alphabet% "é"

-- A two-digit literal cannot inhabit a three-digit vector.
example : True := by
  fail_if_success
    let _ : Vector UInt8 3 := alphabet% "01"
  trivial

@[inline] private def putDigit (alphabet : Alphabet width) (value : Nat) (h : value < 2 ^ width)
    (out : ByteArray) : ByteArray :=
  out.push (alphabet.symbols[value]'h)

/-- The base-2 variants differ only in the order of each byte's bits. -/
private def reverseBits (byte : UInt8) : UInt8 := Id.run do
  let mut out : UInt8 := 0
  for i in [0:8] do
    out := (out <<< 1) ||| ((byte >>> UInt8.ofNat i) &&& 1)
  return out

private def paddingByte : UInt8 := '='.toNat.toUInt8
private def lineFeed : UInt8 := '\n'.toNat.toUInt8

/-- A partial input block occupies a whole padded output block. -/
private def paddedLength (blockBytes blockDigits bytes : Nat) : Nat :=
  ceilDiv bytes blockBytes * blockDigits

/-- Digits carrying data in the last block, before adding padding. -/
private def tailDigits (codec : Codec) (bytes : Nat) : Nat :=
  ceilDiv (bytes * bitsPerByte) codec.width

private theorem blockEnd_le {index size blockBytes : Nat} (h : index < size / blockBytes) :
    index * blockBytes + blockBytes ≤ size := by
  rw [← Nat.succ_mul]
  exact Nat.mul_le_of_le_div blockBytes index.succ size h

#guard (List.range 5).map (paddedLength base64BlockBytes base64BlockDigits) == [0, 4, 4, 4, 8]
#guard (List.range 7).map (paddedLength base32BlockBytes base32BlockDigits) == [0, 8, 8, 8, 8, 8, 16]
#guard (List.range 6).map (tailDigits .base32) == [0, 2, 4, 5, 7, 8]

/-- Encode an arbitrary byte sequence without line wrapping. -/
private def encodeBits (codec : Codec) (input : ByteArray) : ByteArray := Id.run do
  let width := codec.width
  let radix := 2 ^ width
  let symbols := alphabet codec
  let mut out := ByteArray.empty
  let mut bits := 0
  let mut carry : UInt32 := 0
  for byte in input do
    let byte := if codec == .base2lsbf then reverseBits byte else byte
    carry := (carry <<< 8) ||| byte.toUInt32
    bits := bits + 8
    while bits >= width do
      bits := bits - width
      let digit := ((carry >>> UInt32.ofNat bits) &&& UInt32.ofNat (radix - 1)).toNat % radix
      out := putDigit symbols digit (Nat.mod_lt _ (by cases codec <;> decide)) out
    carry := carry &&& UInt32.ofNat (2 ^ bits - 1)
  if bits > 0 then
    let digit := ((carry <<< UInt32.ofNat (width - bits)) &&& UInt32.ofNat (radix - 1)).toNat % radix
    out := putDigit symbols digit (Nat.mod_lt _ (by cases codec <;> decide)) out
  while out.size % codec.quantum != 0 do
    out := out.push paddingByte
  return out

/-- Encode complete three-byte blocks directly into Base64 digits. -/
@[inline] private def pack64 (a b c : UInt8) : UInt32 :=
  (a.toUInt32 <<< 16) ||| (b.toUInt32 <<< 8) ||| c.toUInt32

-- Compare an output bit with its source. The byte bound discharges all
-- tests for overlap with the other lanes, for both 32- and 64-bit words.
local macro "unpack_byte" : tactic =>
  `(tactic| (
    apply UInt8.eq_of_toBitVec_eq
    apply BitVec.eq_of_getLsbD_eq_iff.mpr
    intro i hi
    simp (disch := omega) [BitVec.shiftLeft_eq', BitVec.ushiftRight_eq',
      BitVec.getLsbD_of_ge] <;> grind))

/-- Packing a complete Base64 input block preserves all three bytes. -/
theorem pack64_roundtrip (a b c : UInt8) :
    ((pack64 a b c >>> 16).toUInt8,
      (pack64 a b c >>> 8).toUInt8,
      (pack64 a b c).toUInt8) = (a, b, c) := by
  simp only [Prod.mk.injEq, pack64]
  repeat' constructor
  all_goals unpack_byte

private def encode64 (symbols : Alphabet 6) (input : ByteArray) : ByteArray := Id.run do
  let capacity := paddedLength base64BlockBytes base64BlockDigits input.size
  let mut out := ByteArray.emptyWithCapacity capacity
  let mut index := 0
  while h : index < input.size / base64BlockBytes do
    let i := index * base64BlockBytes
    have hi : i + 2 < input.size := blockEnd_le h
    let a := input[i]'(by omega)
    let b := input[i + 1]'(by omega)
    let c := input[i + 2]'hi
    let word := pack64 a b c
    out := putDigit symbols ((word >>> 18).toNat % 64) (Nat.mod_lt _ (by decide)) out
    out := putDigit symbols ((word >>> 12).toNat % 64) (Nat.mod_lt _ (by decide)) out
    out := putDigit symbols ((word >>> 6).toNat % 64) (Nat.mod_lt _ (by decide)) out
    out := putDigit symbols (word.toNat % 64) (Nat.mod_lt _ (by decide)) out
    index := index + 1
  let tail := input.size % base64BlockBytes
  if htail : tail > 0 then
    let i := input.size / base64BlockBytes * base64BlockBytes
    have hsplit : tail + i = input.size := Nat.mod_add_div' input.size base64BlockBytes
    let a := input[i]'(by omega)
    let b := if h : tail = 2 then input[i + 1]'(by omega) else 0
    let word := pack64 a b 0
    out := putDigit symbols ((word >>> 18).toNat % 64) (Nat.mod_lt _ (by decide)) out
    out := putDigit symbols ((word >>> 12).toNat % 64) (Nat.mod_lt _ (by decide)) out
    if tail == 2 then
      out := putDigit symbols ((word >>> 6).toNat % 64) (Nat.mod_lt _ (by decide)) out
    else out := out.push paddingByte
    out := out.push paddingByte
  return out

/-- Encode five-byte blocks into Base32 digits. -/
@[inline] private def pack32 (a b c d e : UInt8) : UInt64 :=
  (a.toUInt64 <<< 32) ||| (b.toUInt64 <<< 24) |||
    (c.toUInt64 <<< 16) ||| (d.toUInt64 <<< 8) ||| e.toUInt64

/-- Packing a complete Base32 input block preserves all five bytes. -/
theorem pack32_roundtrip (a b c d e : UInt8) :
    ((pack32 a b c d e >>> 32).toUInt8,
      (pack32 a b c d e >>> 24).toUInt8,
      (pack32 a b c d e >>> 16).toUInt8,
      (pack32 a b c d e >>> 8).toUInt8,
      (pack32 a b c d e).toUInt8) = (a, b, c, d, e) := by
  simp only [Prod.mk.injEq, pack32]
  repeat' constructor
  all_goals unpack_byte

private def encode32 (symbols : Alphabet 5) (input : ByteArray) : ByteArray := Id.run do
  let capacity := paddedLength base32BlockBytes base32BlockDigits input.size
  let mut out := ByteArray.emptyWithCapacity capacity
  let mut index := 0
  while h : index < input.size / base32BlockBytes do
    let i := index * base32BlockBytes
    have hi : i + 4 < input.size := blockEnd_le h
    let a := input[i]'(by omega)
    let b := input[i + 1]'(by omega)
    let c := input[i + 2]'(by omega)
    let d := input[i + 3]'(by omega)
    let e := input[i + 4]'hi
    let word := pack32 a b c d e
    out := putDigit symbols ((word >>> 35).toNat % 32) (Nat.mod_lt _ (by decide)) out
    out := putDigit symbols ((word >>> 30).toNat % 32) (Nat.mod_lt _ (by decide)) out
    out := putDigit symbols ((word >>> 25).toNat % 32) (Nat.mod_lt _ (by decide)) out
    out := putDigit symbols ((word >>> 20).toNat % 32) (Nat.mod_lt _ (by decide)) out
    out := putDigit symbols ((word >>> 15).toNat % 32) (Nat.mod_lt _ (by decide)) out
    out := putDigit symbols ((word >>> 10).toNat % 32) (Nat.mod_lt _ (by decide)) out
    out := putDigit symbols ((word >>> 5).toNat % 32) (Nat.mod_lt _ (by decide)) out
    out := putDigit symbols (word.toNat % 32) (Nat.mod_lt _ (by decide)) out
    index := index + 1
  let tail := input.size % base32BlockBytes
  if htail : tail > 0 then
    let i := input.size / base32BlockBytes * base32BlockBytes
    have hsplit : tail + i = input.size := Nat.mod_add_div' input.size base32BlockBytes
    let a := input[i]'(by omega)
    let b := if h : tail ≥ 2 then input[i + 1]'(by omega) else 0
    let c := if h : tail ≥ 3 then input[i + 2]'(by omega) else 0
    let d := if h : tail ≥ 4 then input[i + 3]'(by omega) else 0
    let word := pack32 a b c d 0
    let digits := tailDigits .base32 tail
    for k in [0:base32BlockDigits] do
      if k < digits then
        let shift := (base32BlockDigits - 1 - k) * Codec.base32.width
        let digit := ((word >>> UInt64.ofNat shift).toNat) % 32
        out := putDigit symbols digit (Nat.mod_lt _ (by decide)) out
      else out := out.push paddingByte
  return out

/-- Encode an arbitrary byte sequence without line wrapping. -/
def encode (codec : Codec) (input : ByteArray) : ByteArray :=
  match codec with
  | .base64 => encode64 (alphabet .base64) input
  | .base64url => encode64 (alphabet .base64url) input
  | .base32 => encode32 (alphabet .base32) input
  | .base32hex => encode32 (alphabet .base32hex) input
  | _ => encodeBits codec input

/-- Decoding outcomes retain bytes already emitted before an invalid suffix. -/
structure DecodeResult where
  bytes : ByteArray
  valid : Bool

/-- A fixed-size byte lookup table for decoding one alphabet. -/
private abbrev DigitTable := Vector (Option Nat) UInt8.size

private def digitTable (codec : Codec) : DigitTable := Id.run do
  let symbols := (alphabet codec).symbols
  let mut table : DigitTable := Vector.replicate UInt8.size none
  for index in List.finRange (2 ^ codec.width) do
    let byte := symbols[index.val]
    table := table.set byte.toNat (some index.val) (UInt8.toNat_lt byte)
    if h : codec = .base16 ∧ 'A'.toNat ≤ byte.toNat ∧ byte.toNat ≤ 'F'.toNat then
      let offset := 'a'.toNat - 'A'.toNat
      have lastFits : 'F'.toNat + offset < UInt8.size := by unfold offset; decide
      table := table.set (byte.toNat + offset) (some index.val)
        (Nat.lt_of_le_of_lt (Nat.add_le_add_right h.2.2 offset) lastFits)
  return table

/-- Out-of-alphabet marker used by the byte-oriented fast paths. -/
private def invalidDigit : UInt8 := 0xff

theorem invalidDigit_outside_alphabet (codec : Codec) : 2 ^ codec.width ≤ invalidDigit.toNat := by
  cases codec <;> decide

@[inline] private def readDigit (table : DigitTable) (input : ByteArray)
    (i : Nat) (h : i < input.size) : UInt8 :=
  let byte := input[i]'h
  match table[byte.toNat]'(UInt8.toNat_lt byte) with
  | some digit => UInt8.ofNat digit
  | none => invalidDigit

private def expectedPadding (codec : Codec) (digits : Nat) : Nat :=
  match codec with
  | .base64 | .base64url => if digits == 2 then 2 else if digits == 3 then 1 else 0
  | .base32 | .base32hex =>
    if digits == 2 then 6 else if digits == 4 then 4 else
    if digits == 5 then 3 else if digits == 7 then 1 else 0
  | _ => 0

private def validRemainder (codec : Codec) (digits : Nat) : Bool :=
  match codec with
  | .base64 | .base64url => digits == 0 || digits == 2 || digits == 3
  | .base32 | .base32hex =>
    digits == 0 || digits == 2 || digits == 4 || digits == 5 || digits == 7
  | .base16 => digits == 0
  | .base2msbf | .base2lsbf => true

/-- Decode a power-of-two alphabet. Newlines are ignored; other garbage is optional. -/
private def decodeBits (codec : Codec) (ignoreGarbage : Bool) (input : ByteArray) : DecodeResult := Id.run do
  let width := codec.width
  let radix := 2 ^ width
  let lookup := digitTable codec
  let mut out := ByteArray.empty
  let mut carry := 0
  let mut bits := 0
  let mut seenPadding := false
  let mut paddingCount := 0
  let mut digitsInGroup := 0
  let mut groupStart := 0
  let mut valid := true
  for byte in input do
    if byte == lineFeed then continue
    if byte == paddingByte && codec.quantum > 1 then
      seenPadding := true
      paddingCount := paddingCount + 1
      continue
    match lookup[byte.toNat]'(UInt8.toNat_lt byte) with
    | some digit =>
      if seenPadding then
        if paddingCount != expectedPadding codec digitsInGroup then
          if codec == .base32 || codec == .base32hex then
            out := out.extract 0 groupStart
          valid := false
          break
        seenPadding := false
        paddingCount := 0
        digitsInGroup := 0
      if digitsInGroup == 0 then groupStart := out.size
      carry := carry * radix + digit
      bits := bits + width
      digitsInGroup := (digitsInGroup + 1) % codec.quantum
      if bits >= 8 then
        bits := bits - 8
        out := out.push (UInt8.ofNat (carry / 2 ^ bits))
        carry := carry % 2 ^ bits
    | none =>
      if !ignoreGarbage then
        valid := false
        break
  if bits > 0 && carry != 0 then valid := false
  if !validRemainder codec digitsInGroup then valid := false
  if codec == .base16 && bits != 0 then valid := false
  if seenPadding && paddingCount != expectedPadding codec digitsInGroup then
    if codec == .base32 || codec == .base32hex then
      out := out.extract 0 groupStart
    valid := false
  if codec == .base2lsbf then
    out := ByteArray.mk (out.data.map reverseBits)
  return ⟨out, valid⟩

/-- Decode a newline-free, correctly padded Base64 stream four digits at a time. -/
private def decode64Fast (codec : Codec) (input : ByteArray) : Option ByteArray := Id.run do
  if input.size % base64BlockDigits != 0 then return none
  let lookup := digitTable codec
  let mut out := ByteArray.emptyWithCapacity (input.size / base64BlockDigits * base64BlockBytes)
  let mut i := 0
  while i < input.size do
    if h : i + 3 < input.size then
      let c := input[i + 2]'(by omega)
      let d := input[i + 3]'h
      let x8 := readDigit lookup input i (by omega)
      let y8 := readDigit lookup input (i + 1) (by omega)
      if x8 == invalidDigit || y8 == invalidDigit then return none
      let x := x8.toUInt64
      let y := y8.toUInt64
      if c == paddingByte then
        if d != paddingByte || i + base64BlockDigits != input.size || y % 16 != 0 then return none
        out := out.push (x * 4 + y / 16).toUInt8
        return some out
      let z8 := readDigit lookup input (i + 2) (by omega)
      if z8 == invalidDigit then return none
      let z := z8.toUInt64
      if d == paddingByte then
        if i + base64BlockDigits != input.size || z % 4 != 0 then return none
        out := out.push (x * 4 + y / 16).toUInt8
        out := out.push (y * 16 + z / 4).toUInt8
        return some out
      let w8 := readDigit lookup input (i + 3) (by omega)
      if w8 == invalidDigit then return none
      let w := w8.toUInt64
      let word := (x <<< 18) ||| (y <<< 12) ||| (z <<< 6) ||| w
      out := out.push (word >>> 16).toUInt8
      out := out.push (word >>> 8).toUInt8
      out := out.push word.toUInt8
      i := i + base64BlockDigits
    else return none
  return some out

/-- Decode full Base32 quanta with fixed-width arithmetic. -/
private def decode32Fast (codec : Codec) (input : ByteArray) : Option ByteArray := Id.run do
  if input.size % base32BlockDigits != 0 then return none
  let lookup := digitTable codec
  let mut out := ByteArray.emptyWithCapacity (input.size / base32BlockDigits * base32BlockBytes)
  let mut i := 0
  while i < input.size do
    if h : i + 8 ≤ input.size then
      if input[i + 7]'(by omega) == paddingByte then
        if i + base32BlockDigits != input.size then return none
        let tail := decodeBits codec false (input.extract i input.size)
        if !tail.valid then return none
        return some (out ++ tail.bytes)
      let a := readDigit lookup input i (by omega)
      let b := readDigit lookup input (i + 1) (by omega)
      let c := readDigit lookup input (i + 2) (by omega)
      let d := readDigit lookup input (i + 3) (by omega)
      let e := readDigit lookup input (i + 4) (by omega)
      let f := readDigit lookup input (i + 5) (by omega)
      let g := readDigit lookup input (i + 6) (by omega)
      let z := readDigit lookup input (i + 7) (by omega)
      if a == invalidDigit || b == invalidDigit || c == invalidDigit || d == invalidDigit ||
          e == invalidDigit || f == invalidDigit || g == invalidDigit || z == invalidDigit then
        return none
      let word := (a.toUInt64 <<< 35) ||| (b.toUInt64 <<< 30) |||
        (c.toUInt64 <<< 25) ||| (d.toUInt64 <<< 20) |||
        (e.toUInt64 <<< 15) ||| (f.toUInt64 <<< 10) |||
        (g.toUInt64 <<< 5) ||| z.toUInt64
      out := out.push (word >>> 32).toUInt8
      out := out.push (word >>> 24).toUInt8
      out := out.push (word >>> 16).toUInt8
      out := out.push (word >>> 8).toUInt8
      out := out.push word.toUInt8
      i := i + base32BlockDigits
    else return none
  return some out

/-- Decode with a block path for common valid streams and a general recovery path. -/
def decode (codec : Codec) (ignoreGarbage : Bool) (input : ByteArray) : DecodeResult :=
  let fast := match codec with
    | .base64 | .base64url => decode64Fast codec input
    | .base32 | .base32hex => decode32Fast codec input
    | _ => none
  match fast with
  | some bytes => ⟨bytes, true⟩
  | none => decodeBits codec ignoreGarbage input

/-- Decoder state for inputs that contain newlines, padding, or malformed data.
The last digit group stays staged until its padding can be checked. -/
structure BitsDecodeState where
  table : DigitTable
  carry : Nat := 0
  bits : Nat := 0
  seenPadding : Bool := false
  paddingCount : Nat := 0
  digitsInGroup : Nat := 0
  staged : ByteArray := ByteArray.empty
  valid : Bool := true
  halted : Bool := false
  dropStaged : Bool := false

private def BitsDecodeState.initial (codec : Codec) : BitsDecodeState :=
  { table := digitTable codec }

/-- The general decoder transition is pure and retains only one output group. -/
private def decodeBitsStreamChunk (codec : Codec) (ignoreGarbage : Bool)
    (initial : BitsDecodeState) (input : ByteArray) : BitsDecodeState × ByteArray := Id.run do
  let mut state := initial
  let mut emitted := ByteArray.empty
  let width := codec.width
  let radix := 2 ^ width
  for byte in input do
    if state.halted then break
    if byte == lineFeed then continue
    if byte == paddingByte && codec.quantum > 1 then
      state := { state with seenPadding := true, paddingCount := state.paddingCount + 1 }
      continue
    match state.table[byte.toNat]'(UInt8.toNat_lt byte) with
    | some digit =>
      if state.seenPadding then
        if state.paddingCount != expectedPadding codec state.digitsInGroup then
          let dropGroup := codec == .base32 || codec == .base32hex
          state := { state with valid := false, halted := true, dropStaged := dropGroup }
          break
        state := { state with seenPadding := false, paddingCount := 0, digitsInGroup := 0 }
      if state.digitsInGroup == 0 then
        emitted := emitted ++ state.staged
        state := { state with staged := ByteArray.empty }
      let carry := state.carry * radix + digit
      let bits := state.bits + width
      let digitsInGroup := (state.digitsInGroup + 1) % codec.quantum
      if bits >= 8 then
        let remaining := bits - 8
        state := { state with carry := carry % 2 ^ remaining, bits := remaining, digitsInGroup := digitsInGroup, staged := state.staged.push (UInt8.ofNat (carry / 2 ^ remaining)) }
      else
        state := { state with carry := carry, bits := bits, digitsInGroup := digitsInGroup }
    | none =>
      if !ignoreGarbage then
        state := { state with valid := false, halted := true }
  let output := if codec == .base2lsbf then
    ByteArray.mk (emitted.data.map reverseBits) else emitted
  return (state, output)

private def finishBitsDecode (codec : Codec) (state : BitsDecodeState) : DecodeResult :=
  let paddingBad := state.seenPadding &&
    state.paddingCount != expectedPadding codec state.digitsInGroup
  let dropGroup := state.dropStaged ||
    (paddingBad && (codec == .base32 || codec == .base32hex))
  let bytes := if dropGroup then ByteArray.empty else state.staged
  let bytes := if codec == .base2lsbf then
    ByteArray.mk (bytes.data.map reverseBits) else bytes
  let valid := state.valid && !(state.bits > 0 && state.carry != 0) &&
    validRemainder codec state.digitsInGroup &&
    !(codec == .base16 && state.bits != 0) && !paddingBad
  ⟨bytes, valid⟩

/-- A chunk retains the requested complete blocks and only the partial block
after them. The encoder keeps zero full blocks and the decoder keeps one. -/
theorem blockTail_size (input : ByteArray) (block keep : Nat) (h : keep ≤ input.size / block) :
    (input.extract ((input.size / block - keep) * block) input.size).size =
      keep * block + input.size % block := by
  rw [ByteArray.size_extract, Nat.min_self]
  have total : (input.size / block - keep) * block + keep * block + input.size % block =
      input.size := by
    rw [← Nat.add_mul, Nat.sub_add_cancel h, Nat.add_comm, Nat.mul_comm, Nat.mod_add_div]
  omega

/-- Fast blocks retain their last quantum; a general state takes over if a
chunk contains characters that require recovery or padding validation. -/
structure FastDecodeWindow (codec : Codec) where
  bytes : ByteArray
  bounded : bytes.size < 2 * codec.quantum

def FastDecodeWindow.empty (codec : Codec) : FastDecodeWindow codec :=
  ⟨ByteArray.empty, by simp [Codec.quantum_pos]⟩

inductive DecodeStreamState (codec : Codec) where
  | fast (pending : FastDecodeWindow codec)
  | general (state : BitsDecodeState)

/-- Decode one input chunk without retaining the whole operand. -/
def decodeStreamChunk (codec : Codec) (ignoreGarbage : Bool)
    (state : DecodeStreamState codec) (chunk : ByteArray) :
    DecodeStreamState codec × ByteArray :=
  match state with
  | .general bits =>
    let (next, output) := decodeBitsStreamChunk codec ignoreGarbage bits chunk
    (.general next, output)
  | .fast pending =>
    let input := pending.bytes ++ chunk
    let recover := fun (_ : Unit) =>
      let (next, output) := decodeBitsStreamChunk codec ignoreGarbage
        (BitsDecodeState.initial codec) input
      (DecodeStreamState.general next, output)
    let groups := input.size / codec.quantum
    if small : groups ≤ 1 then
      have bound : input.size < 2 * codec.quantum :=
        (Nat.div_lt_iff_lt_mul codec.quantum_pos).mp (Nat.lt_succ_of_le small)
      (.fast ⟨input, bound⟩, ByteArray.empty)
    else
      -- Keep the last group until we know whether it contains final padding.
      let readyGroups := groups - 1
      let endOffset := readyGroups * codec.quantum
      let completeBlocks := input.extract 0 endOffset
      let fast := match codec with
        | .base64 | .base64url => decode64Fast codec completeBlocks
        | .base32 | .base32hex => decode32Fast codec completeBlocks
        | _ => none
      let fullBytes := readyGroups * codec.inputQuantum
      match fast with
      | some output =>
        if output.size == fullBytes then
          let remainder := input.extract endOffset input.size
          have bound : remainder.size < 2 * codec.quantum := by
            have full : 1 ≤ groups := by omega
            have tail : remainder.size = 1 * codec.quantum + input.size % codec.quantum :=
              blockTail_size input codec.quantum 1 full
            have := Nat.mod_lt input.size codec.quantum_pos
            omega
          (.fast ⟨remainder, bound⟩, output)
        else recover ()
      | none => recover ()

-- A full quantum plus a partial one stays buffered. The next byte unlocks
-- precisely the first quantum and leaves the padded suffix for validation.
#guard
  let (first, a) := decodeStreamChunk .base64 false (.fast (FastDecodeWindow.empty .base64))
    "YWJjZA=".toUTF8
  let (next, b) := decodeStreamChunk .base64 false first "=".toUTF8
  a.isEmpty && b == "abc".toUTF8 && (match next with
    | .fast pending => pending.bytes == "ZA==".toUTF8
    | .general _ => false)

/-- Finish validation after the last input chunk. -/
def finishDecodeStream (codec : Codec) (ignoreGarbage : Bool)
    (state : DecodeStreamState codec) : DecodeResult :=
  match state with
  | .fast pending => decode codec ignoreGarbage pending.bytes
  | .general bits => finishBitsDecode codec bits

/-- Wrap output after `columns` bytes, appending a newline to nonempty output. -/
def wrap (input : ByteArray) (columns : Nat) : ByteArray := Id.run do
  if columns == 0 || input.isEmpty then return input
  let mut out := ByteArray.emptyWithCapacity (input.size + input.size / columns + 1)
  let mut offset := 0
  while offset < input.size do
    let count := min columns (input.size - offset)
    out := input.copySlice offset out out.size count false
    out := out.push lineFeed
    offset := offset + count
  return out

/-- Pure state carried between bounded input reads during encoding. -/
structure EncodeStreamState (codec : Codec) (columns : Nat) where
  pending : ByteArray
  pendingBound : pending.size < codec.inputQuantum
  column : Nat
  columnBound : columns = 0 ∨ column < columns

def EncodeStreamState.empty (codec : Codec) (columns : Nat) :
    EncodeStreamState codec columns :=
  ⟨ByteArray.empty, by simp [Codec.inputQuantum_pos], 0, by omega⟩

/-- Wrap one encoded chunk while carrying its current output column. -/
private def wrapStreamChunk (columns column : Nat) (encoded : ByteArray) : Nat × ByteArray := Id.run do
  if columns == 0 then return (0, encoded)
  let mut out := ByteArray.emptyWithCapacity (encoded.size + encoded.size / columns + 2)
  let mut offset := 0
  let mut column := column % columns
  while offset < encoded.size do
    let count := min (columns - column) (encoded.size - offset)
    out := encoded.copySlice offset out out.size count false
    offset := offset + count
    column := column + count
    if column == columns then
      out := out.push lineFeed
      column := 0
  return (column, out)

/-- Consume complete encoding blocks, retaining at most one partial block. -/
def encodeStreamChunk (codec : Codec) (columns : Nat)
    (state : EncodeStreamState codec columns) (chunk : ByteArray) :
    EncodeStreamState codec columns × ByteArray :=
  let input := state.pending ++ chunk
  let complete := input.size / codec.inputQuantum * codec.inputQuantum
  let encoded := encode codec (input.extract 0 complete)
  let pending := input.extract complete input.size
  let (rawColumn, output) := wrapStreamChunk columns state.column encoded
  let column := if columns == 0 then 0 else rawColumn % columns
  have pendingBound : pending.size < codec.inputQuantum := by
    have tail : pending.size = input.size % codec.inputQuantum := by
      simpa [pending, complete] using blockTail_size input codec.inputQuantum 0 (Nat.zero_le _)
    rw [tail]
    exact Nat.mod_lt _ codec.inputQuantum_pos
  have columnBound : columns = 0 ∨ column < columns := by
    simp only [column]
    by_cases h : columns = 0
    · simp [h]
    · simp [h, Nat.mod_lt _ (Nat.pos_of_ne_zero h)]
  (⟨pending, pendingBound, column, columnBound⟩, output)

/-- Flush the final partial input block and terminate a nonempty output line. -/
def finishEncodeStream (codec : Codec) (columns : Nat)
    (state : EncodeStreamState codec columns) : ByteArray :=
  let encoded := encode codec state.pending
  let (column, output) := wrapStreamChunk columns state.column encoded
  if columns > 0 && column > 0 then output.push lineFeed else output

theorem wrap_empty (columns : Nat) : wrap ByteArray.empty columns = ByteArray.empty := by
  simp [wrap, ByteArray.isEmpty]

theorem base64_abc : encode .base64 "abc".toUTF8 = "YWJj".toUTF8 := by
  native_decide

theorem base32_abc : encode .base32 "abc".toUTF8 = "MFRGG===".toUTF8 := by
  native_decide

theorem base64_abc_decode : (decode .base64 false "YWJj".toUTF8).bytes = "abc".toUTF8 := by
  native_decide

theorem base32_abc_decode : (decode .base32 false "MFRGG===".toUTF8).bytes = "abc".toUTF8 := by
  native_decide

/-- Splitting an encoded quantum across reads does not lose its digits. -/
theorem base64_stream_split :
    let (first, a) := decodeStreamChunk .base64 false (.fast (FastDecodeWindow.empty .base64)) "YW".toUTF8
    let (last, b) := decodeStreamChunk .base64 false first "Jj".toUTF8
    a ++ b ++ (finishDecodeStream .base64 false last).bytes = "abc".toUTF8 := by
  native_decide

set_option maxRecDepth 2048 in
/-- The general path retains its bit carry across a newline and a read boundary. -/
theorem base64_general_stream_split :
    let (first, a) := decodeBitsStreamChunk .base64 false
      (BitsDecodeState.initial .base64) "YW\n".toUTF8
    let (last, b) := decodeBitsStreamChunk .base64 false first "Jj".toUTF8
    a ++ b ++ (finishBitsDecode .base64 last).bytes = "abc".toUTF8 := by
  native_decide

/-- The two non-power-of-two formats supported by `basenc`. -/
inductive Format where
  | power (codec : Codec)
  | base58
  | z85
  deriving BEq, DecidableEq

private def base58Alphabet : Vector UInt8 58 :=
  alphabet% "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz"

private def z85Alphabet : Vector UInt8 85 :=
  alphabet% "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ.-:+=^!/*?&<>()[]{}@%$#"

private def base58Digits (number : Nat) : List UInt8 :=
  if number == 0 then [] else go number []
where
  go (number : Nat) (acc : List UInt8) : List UInt8 :=
    if h : number = 0 then acc
    else go (number / 58) (base58Alphabet[number % 58]'(by omega) :: acc)
  termination_by number
  decreasing_by
    apply Nat.div_lt_self
    · omega
    · decide

private def base58Encode (input : ByteArray) : ByteArray := Id.run do
  let mut number := 0
  let mut leading := 0
  let mut nonzero := false
  for byte in input do
    if !nonzero && byte == 0 then leading := leading + 1
    else nonzero := true
    number := number * UInt8.size + byte.toNat
  let digits := List.replicate leading base58Alphabet[0] ++ base58Digits number
  return ByteArray.mk digits.toArray

structure Base58DecodeState where
  number : Nat := 0
  leading : Nat := 0
  nonzero : Bool := false
  valid : Bool := true
  halted : Bool := false

/-- Base58 needs a growing positional accumulator, but no input byte buffer. -/
def base58DecodeChunk (ignoreGarbage : Bool) (initial : Base58DecodeState)
    (input : ByteArray) : Base58DecodeState × ByteArray := Id.run do
  let mut state := initial
  for byte in input do
    if state.halted then break
    if byte == lineFeed then continue
    match base58Alphabet.toList.idxOf? byte with
    | some digit =>
      let leading := if !state.nonzero && digit == 0 then state.leading + 1 else state.leading
      let nonzero := state.nonzero || digit != 0
      state := { state with number := state.number * 58 + digit, leading := leading, nonzero := nonzero }
    | none =>
      if !ignoreGarbage then state := { state with valid := false, halted := true }
  return (state, ByteArray.empty)

def finishBase58Decode (state : Base58DecodeState) : DecodeResult := Id.run do
  let mut number := state.number
  let mut bytes : List UInt8 := []
  while number > 0 do
    bytes := UInt8.ofNat (number % UInt8.size) :: bytes
    number := number / UInt8.size
  return ⟨ByteArray.mk ((List.replicate state.leading (0 : UInt8) ++ bytes).toArray), state.valid⟩

private def base58Decode (input : ByteArray) (ignoreGarbage : Bool) : DecodeResult :=
  let (state, _) := base58DecodeChunk ignoreGarbage {} input
  finishBase58Decode state

/-- Z85 interprets each block as a big-endian 32-bit integer. -/
@[inline] private def packZ85 (a b c d : UInt8) : UInt32 :=
  (a.toUInt32 <<< 24) ||| (b.toUInt32 <<< 16) ||| (c.toUInt32 <<< 8) ||| d.toUInt32

theorem packZ85_roundtrip (a b c d : UInt8) :
    ((packZ85 a b c d >>> 24).toUInt8,
      (packZ85 a b c d >>> 16).toUInt8,
      (packZ85 a b c d >>> 8).toUInt8,
      (packZ85 a b c d).toUInt8) = (a, b, c, d) := by
  simp only [Prod.mk.injEq, packZ85]
  repeat' constructor
  all_goals unpack_byte

private def z85Encode (input : ByteArray) : Option ByteArray := Id.run do
  if input.size % 4 != 0 then return none
  let mut out := ByteArray.empty
  for index in List.finRange (input.size / 4) do
    let i := index.val
    let j := i * 4
    let word := packZ85 (input[j]'(by omega)) (input[j + 1]'(by omega))
      (input[j + 2]'(by omega)) (input[j + 3]'(by omega))
    let mut n := word.toNat
    let mut block : Vector UInt8 5 := Vector.replicate 5 0
    for index in List.finRange 5 do
      let k := index.val
      block := block.set (4 - k) (z85Alphabet[n % 85]'(by omega)) (by omega)
      n := n / 85
    out := out ++ ByteArray.mk block.toArray
  return some out

structure Z85DecodeState where
  value : Nat := 0
  count : Nat := 0
  valid : Bool := true
  halted : Bool := false

/-- Z85 emits complete four-byte blocks as five digits become available. -/
def z85DecodeChunk (ignoreGarbage : Bool) (initial : Z85DecodeState)
    (input : ByteArray) : Z85DecodeState × ByteArray := Id.run do
  let mut state := initial
  let mut out := ByteArray.empty
  for byte in input do
    if state.halted then break
    if byte == lineFeed then continue
    match z85Alphabet.toList.idxOf? byte with
    | none =>
      if !ignoreGarbage then state := { state with valid := false, halted := true }
    | some digit =>
      let value := state.value * 85 + digit
      let count := state.count + 1
      if count == 5 then
        if value >= UInt32.size then
          state := { state with valid := false, halted := true }
          break
        let word := value.toUInt32
        out := out.push (word >>> 24).toUInt8
        out := out.push (word >>> 16).toUInt8
        out := out.push (word >>> 8).toUInt8
        out := out.push word.toUInt8
        state := { state with value := 0, count := 0 }
      else state := { state with value := value, count := count }
  return (state, out)

def finishZ85Decode (state : Z85DecodeState) : Bool :=
  state.valid && state.count == 0

private def z85Decode (input : ByteArray) (ignoreGarbage : Bool) : DecodeResult :=
  let (state, out) := z85DecodeChunk ignoreGarbage {} input
  ⟨out, finishZ85Decode state⟩

theorem base58_stream_split :
    let (first, _) := base58DecodeChunk false {} "Zi".toUTF8
    let (last, _) := base58DecodeChunk false first "Ca".toUTF8
    (finishBase58Decode last).bytes = "abc".toUTF8 := by
  native_decide

theorem z85_stream_split :
    let (first, a) := z85DecodeChunk false {} "vp".toUTF8
    let (_, b) := z85DecodeChunk false first "A.S".toUTF8
    a ++ b = "abcd".toUTF8 := by
  native_decide

/-- Encode with any `basenc` format, rejecting a partial Z85 block. -/
def encodeFormat (format : Format) (input : ByteArray) : Option ByteArray :=
  match format with
  | .power codec => some (encode codec input)
  | .base58 => some (base58Encode input)
  | .z85 => z85Encode input

/-- Decode with any `basenc` format. -/
def decodeFormat (format : Format) (ignoreGarbage : Bool) (input : ByteArray) : DecodeResult :=
  match format with
  | .power codec => decode codec ignoreGarbage input
  | .base58 => base58Decode input ignoreGarbage
  | .z85 => z85Decode input ignoreGarbage

end Lutils.BaseEncoding
