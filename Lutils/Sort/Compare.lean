-- SPDX-License-Identifier: Apache-2.0
/- Numeric comparisons on raw sort keys. -/
import Lutils.Shared.VersionOrder

namespace Lutils.SortOrder

private def splitSign : List UInt8 → Bool × List UInt8
  | 45 :: rest => (true, rest)
  | 43 :: rest => (false, rest)
  | bytes => (false, bytes)

/-- An incomplete exponent leaves the preceding number unchanged. Cap the
exponent beyond any possible cancellation with this key's decimal point. -/
private def readExponent (bytes : List UInt8) (limit : Nat) : Int :=
  let (negative, rest) := splitSign bytes
  let n := (rest.takeWhile isDigitByte).foldl
    (fun n d => min limit (10 * n + (d.toNat - 48))) 0
  if negative then -Int.ofNat n else Int.ofNat n

private def infinity : Nat := 32767 * 2^63

/-- Order-preserving magnitude for the 64-bit significand and 15-bit biased
exponent of x86 extended precision. Round once, including subnormals.
The high bit of a normal significand contributes one to the exponent. -/
private def roundedMagnitude (num den : Nat) : Nat :=
  let approx := Int.ofNat num.log2 - Int.ofNat den.log2
  let below := (num <<< (-approx).toNat) < (den <<< approx.toNat)
  let exponent := max (-16382) (if below then approx - 1 else approx)
  let shift := 63 - exponent
  let n := num <<< shift.toNat
  let d := den <<< (-shift).toNat
  let q := n / d
  let r := 2 * (n % d)
  let rounded := if r > d || (r == d && q % 2 == 1) then q + 1 else q
  min infinity ((exponent + 16382).toNat * 2^63 + rounded)

/-- The first discarded nonzero digit distinguishes exact ties. Even the
smallest binary rounding midpoint has at most 16446 decimal places. -/
private def magnitude (hex : Bool) (digits : List UInt8) (point : Int) : Nat := Id.run do
  if digits.isEmpty || point < -16446 then return 0
  if point > 16388 then return infinity
  let limit := if hex then 24 else 17000
  let kept := digits.take limit
  let base := if hex then 16 else 10
  let mut n := kept.foldl (fun n d => n * base + (if d ≤ 57 then d.toNat - 48 else d.toNat - 55)) 0
  let mut places := kept.length
  if (digits.drop limit).any (· != 48) then
    n := n * base + 1
    places := places + 1
  let power := point - Int.ofNat (places * (if hex then 4 else 1))
  let radix := if hex then 2 else 10
  return roundedMagnitude (n * radix ^ power.toNat) (radix ^ (-power).toNat)

/-- General numeric order starts with failed conversions, then signed NaNs,
then the extended real numbers. Only the initial numeric prefix is used. -/
private def generalKey (key : ByteArray) : Nat × Int := Id.run do
  let trimmed := key.toList.dropWhile fun b => b == 32 || (9 ≤ b && b ≤ 13)
  let (negative, raw) := splitSign trimmed
  let bytes := raw.map fun b => if 97 ≤ b && b ≤ 122 then b - 32 else b
  let sign : Int := if negative then -1 else 1
  if bytes.take 3 == [78, 65, 78] then return (if negative then 1 else 2, 0)
  if bytes.take 3 == [73, 78, 70] then return (3, sign * Int.ofNat infinity)
  let hex := bytes.take 2 == [48, 88]
  let digit := fun b => isDigitByte b || (hex && 65 ≤ b && b ≤ 70)
  let (whole, rest) := (if hex then bytes.drop 2 else bytes).span digit
  let (frac, tail) := if rest.head? == some 46 then rest.tail.span digit else ([], rest)
  -- Without any hexadecimal digits, the leading zero is still a decimal number.
  if whole.isEmpty && frac.isEmpty && !hex then return (0, 0)
  let exp := if tail.head? == some (if hex then 80 else 69) then
      readExponent tail.tail (4 * key.size + 20000)
    else 0
  let digits := (whole ++ frac).dropWhile (· == 48)
  let point := (Int.ofNat digits.length - Int.ofNat frac.length) * (if hex then 4 else 1) + exp
  return (3, sign * Int.ofNat (magnitude hex digits point))

def general (a b : ByteArray) : Ordering :=
  let (categoryA, valueA) := generalKey a
  let (categoryB, valueB) := generalKey b
  if categoryA == categoryB then compare valueA valueB else compare categoryA categoryB

#guard general "1.25e+2".toUTF8 "125".toUTF8 == .eq
#guard general "0x1.8p+2".toUTF8 "+6".toUTF8 == .eq
#guard general "-1e9999999".toUTF8 "-inf".toUTF8 == .eq
#guard general "1e-9999999".toUTF8 "-0".toUTF8 == .eq
#guard general "NaN".toUTF8 "-Infinity".toUTF8 == .lt
#guard general "18446744073709551616".toUTF8 "18446744073709551617".toUTF8 == .eq
#guard general "18446744073709551616".toUTF8 "18446744073709551618".toUTF8 == .lt

end Lutils.SortOrder
