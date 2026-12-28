-- SPDX-License-Identifier: Apache-2.0
/- Numeric comparisons on raw sort keys. -/
import Lutils.Shared.Ascii
import Lutils.Shared.VersionOrder

namespace Lutils.SortOrder

private def splitSign : List UInt8 → Bool × List UInt8
  | [] => (false, [])
  | b :: rest =>
    if b == '-'.toNat.toUInt8 then (true, rest)
    else if b == '+'.toNat.toUInt8 then (false, rest)
    else (false, b :: rest)

/-- The reader has already validated each digit and folded letters to uppercase. -/
private def digitValue (d : UInt8) : Nat :=
  if Ascii.isDigit d then d.toNat - '0'.toNat else 10 + (d.toNat - 'A'.toNat)

-- A hexadecimal digit advances the binary exponent by four. Decimal
-- exponents already count digits in the input radix.
private def bitsPerHexDigit : Nat := 4
private def exponentStep (hex : Bool) : Nat := if hex then bitsPerHexDigit else 1

-- Leave room for the entire extended-precision range after cancellation.
private def exponentHeadroom : Nat := 20_000

/-- An incomplete exponent leaves the preceding number unchanged. Cap the
exponent beyond any possible cancellation with this key's decimal point. -/
private def readExponent (bytes : List UInt8) (keySize : Nat) : Int :=
  let limit := bitsPerHexDigit * keySize + exponentHeadroom
  let (negative, rest) := splitSign bytes
  let n := (rest.takeWhile Ascii.isDigit).foldl (fun n d => min limit (10 * n + digitValue d)) 0
  if negative then -Int.ofNat n else Int.ofNat n

-- x86 extended precision counts the explicit integer bit in the significand.
private def significandBits : Nat := 64
private def fractionBits := significandBits - 1
private def exponentBits : Nat := 15
private def exponentBias : Int := Int.ofNat (2 ^ (exponentBits - 1) - 1)
private def minNormalExponent : Int := 1 - exponentBias
private def halfSubnormalExponent : Int := minNormalExponent - significandBits
private def overflowPoint : Int := exponentBias + 1 + bitsPerHexDigit
private def infinity : Nat := (2 ^ exponentBits - 1) <<< fractionBits

private def roundEven (n d : Nat) : Nat :=
  let q := n / d
  let twiceRest := 2 * (n % d)
  if twiceRest > d ∨ (twiceRest = d ∧ q % 2 = 1) then q + 1 else q

private theorem roundEven_half (q : Nat) : roundEven (2 * q + 1) 2 = q + q % 2 := by
  dsimp only [roundEven]
  split <;> omega

/-- Compare the ratio to the candidate power of two without dividing. -/
private def binaryExponent (num den : Nat) : Int :=
  let approx := Int.ofNat num.log2 - Int.ofNat den.log2
  if (num <<< (-approx).toNat) < (den <<< approx.toNat) then approx - 1 else approx

/-- Order-preserving magnitude for the 64-bit significand and 15-bit biased
exponent of x86 extended precision. Round once, including subnormals.
The high bit of a normal significand contributes one to the exponent. -/
private def roundedMagnitude (num den : Nat) : Nat :=
  let exponent := max minNormalExponent (binaryExponent num den)
  let shift := Int.ofNat fractionBits - exponent
  let rounded := roundEven (num <<< shift.toNat) (den <<< (-shift).toNat)
  let exponentField := (exponent - minNormalExponent).toNat <<< fractionBits
  min infinity (exponentField + rounded)

-- Keep enough digits to distinguish binary rounding midpoints, including
-- half the smallest subnormal, which needs 16446 decimal places.
private def hexDigitLimit : Nat := 24
private def decimalDigitLimit : Nat := 17_000

/-- Preserve a discarded nonzero tail as one extra digit to break exact ties. -/
private def significantDigits (hex : Bool) (digits : List UInt8) : Nat × Nat :=
  let limit := if hex then hexDigitLimit else decimalDigitLimit
  let kept := digits.take limit
  let base := if hex then 16 else 10
  let n := kept.foldl (fun n d => n * base + digitValue d) 0
  if (digits.drop limit).any (· != '0'.toNat.toUInt8) then (n * base + 1, kept.length + 1)
  else (n, kept.length)

private def magnitude (hex : Bool) (digits : List UInt8) (point : Int) : Nat :=
  if digits.isEmpty || point < halfSubnormalExponent then 0
  else if point > overflowPoint then infinity
  else
    let (n, places) := significantDigits hex digits
    let power := point - Int.ofNat (places * exponentStep hex)
    let radix := if hex then 2 else 10
    roundedMagnitude (n * radix ^ power.toNat) (radix ^ (-power).toNat)

/-- General numeric order starts with failed conversions, then signed NaNs,
then the extended real numbers. Only the initial numeric prefix is used. -/
private inductive GeneralKey where
  | invalid | negativeNaN | positiveNaN | number (value : Int)
  deriving Ord

private def generalKey (key : ByteArray) : GeneralKey := Id.run do
  let trimmed := key.toList.dropWhile Ascii.isSpace
  let (negative, raw) := splitSign trimmed
  let bytes := raw.map Ascii.toUpper
  let sign : Int := if negative then -1 else 1
  if "NAN".toUTF8.toList.isPrefixOf bytes then return if negative then .negativeNaN else .positiveNaN
  if "INF".toUTF8.toList.isPrefixOf bytes then return .number (sign * Int.ofNat infinity)
  let hexDigits := "0X".toUTF8.toList.isPrefixOf? bytes
  let hex := hexDigits.isSome
  let digit := if hex then Ascii.isHexDigit else Ascii.isDigit
  let (whole, rest) := (hexDigits.getD bytes).span digit
  let (frac, tail) :=
    if rest.head? == some '.'.toNat.toUInt8 then rest.tail.span digit else ([], rest)
  -- Without any hexadecimal digits, the leading zero is still a decimal number.
  if whole.isEmpty && frac.isEmpty && !hex then return .invalid
  let exponentMarker := if hex then 'P' else 'E'
  let exp := if tail.head? == some exponentMarker.toNat.toUInt8 then
      readExponent tail.tail key.size
    else 0
  let digits := (whole ++ frac).dropWhile (· == '0'.toNat.toUInt8)
  let point := (Int.ofNat digits.length - Int.ofNat frac.length) * exponentStep hex + exp
  return .number (sign * Int.ofNat (magnitude hex digits point))

def general (a b : ByteArray) : Ordering :=
  compare (generalKey a) (generalKey b)

#guard general "1.25e+2".toUTF8 "125".toUTF8 == .eq
#guard general "0x1.8p+2".toUTF8 "+6".toUTF8 == .eq
#guard general "\t-0xa.fp4".toUTF8 "-175".toUTF8 == .eq
#guard general "abc".toUTF8 "-nan".toUTF8 == .lt
#guard general "-NaN".toUTF8 "+nAn".toUTF8 == .lt
#guard general "-1e9999999".toUTF8 "-inf".toUTF8 == .eq
#guard general "1e-9999999".toUTF8 "-0".toUTF8 == .eq
#guard general "NaN".toUTF8 "-Infinity".toUTF8 == .lt
#guard general "18446744073709551616".toUTF8 "18446744073709551617".toUTF8 == .eq
#guard general "18446744073709551616".toUTF8 "18446744073709551618".toUTF8 == .lt
#guard general "18446744073709551619".toUTF8 "18446744073709551620".toUTF8 == .eq
#guard general "0x1p-16446".toUTF8 "0".toUTF8 == .eq
#guard general "0x3p-16446".toUTF8 "0x1p-16444".toUTF8 == .eq
#guard general "0x1p16383".toUTF8 "inf".toUTF8 == .lt
#guard general "0x1p16384".toUTF8 "inf".toUTF8 == .eq

end Lutils.SortOrder
