-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

/- FIPS 202, Keccak-f[1600] and fixed-output SHA-3 on byte-aligned data.
   https://doi.org/10.6028/NIST.FIPS.202 -/
namespace Lutils.Sha3

inductive Width where
  | sha224 | sha256 | sha384 | sha512

def Width.bytes : Width → Nat
  | .sha224 => 28
  | .sha256 => 32
  | .sha384 => 48
  | .sha512 => 64

private abbrev State := Vector UInt64 25

-- Lanes are stored in x + 5*y order, with byte zero least significant.
private def lane (x y : Nat) : Fin 25 := ⟨x % 5 + 5 * (y % 5), by omega⟩

private def rho : Vector UInt64 25 := #v[
   0,  1, 62, 28, 27, 36, 44,  6, 55, 20,  3, 10, 43, 25, 39,
  41, 45, 15, 21,  8, 18,  2, 61, 56, 14]

private def roundConstants : Array UInt64 := #[
  0x0000000000000001, 0x0000000000008082, 0x800000000000808a, 0x8000000080008000,
  0x000000000000808b, 0x0000000080000001, 0x8000000080008081, 0x8000000000008009,
  0x000000000000008a, 0x0000000000000088, 0x0000000080008009, 0x000000008000000a,
  0x000000008000808b, 0x800000000000008b, 0x8000000000008089, 0x8000000000008003,
  0x8000000000008002, 0x8000000000000080, 0x000000000000800a, 0x800000008000000a,
  0x8000000080008081, 0x8000000000008080, 0x0000000080000001, 0x8000000080008008]

@[inline] private def rotate (w byBits : UInt64) : UInt64 :=
  (w <<< byBits) ||| (w >>> (64 - byBits))

private def permute (initial : State) : State := Id.run do
  let mut a := initial
  for rc in roundConstants do
    let col : Vector UInt64 5 := Vector.ofFn fun i =>
      let x := i.val
      a[lane x 0] ^^^ a[lane x 1] ^^^ a[lane x 2] ^^^ a[lane x 3] ^^^ a[lane x 4]
    let mut b : State := Vector.replicate 25 0
    for x in [0:5] do
      let d := col.get ⟨(x + 4) % 5, by omega⟩ ^^^
        rotate (col.get ⟨(x + 1) % 5, by omega⟩) 1
      for y in [0:5] do
        let i := lane x y
        b := b.set (lane y (2 * x + 3 * y)) (rotate (a[i] ^^^ d) rho[i])
    a := Vector.ofFn fun i =>
      let x := i.val % 5
      let y := i.val / 5
      b[i] ^^^ (~~~b[lane (x + 1) y] &&& b[lane (x + 2) y])
    a := a.set 0 (a[0] ^^^ rc)
  return a

def digest (width : Width) (data : ByteArray) : String := Id.run do
  let rate := 200 - 2 * width.bytes
  let mut state : State := Vector.replicate 25 0
  -- Always absorb the last padded block, including for exact multiples.
  for block in [0:data.size / rate + 1] do
    for pos in [0:rate] do
      let offset := block * rate + pos
      let byte : UInt8 := if offset == data.size then 6 else data.data.getD offset 0
      let byte := if pos + 1 == rate && offset >= data.size then byte ^^^ 128 else byte
      let i := lane (pos / 8) (pos / 40)
      state := state.set i (state[i] ^^^ (byte.toUInt64 <<< (8 * (pos % 8)).toUInt64))
    state := permute state
  let mut out := ByteArray.empty
  for pos in [0:width.bytes] do
    let word := state[lane (pos / 8) (pos / 40)]
    out := out.push (word >>> (8 * (pos % 8)).toUInt64).toUInt8
  return hexEncode out

theorem digest_abc : digest .sha256 "abc".toUTF8 =
    "3a985da74fe225b2045c172d6bd390bd855f086e3e9d525b46bfe24511431532" := by
  native_decide

end Lutils.Sha3
