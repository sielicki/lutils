-- SPDX-License-Identifier: Apache-2.0
/- Comparisons on raw sort keys, including numeric runs too long for machine integers. -/
namespace Lutils.SortOrder

def isDigitByte (b : UInt8) : Bool := 48 ≤ b && b ≤ 57

def isAlphaByte (b : UInt8) : Bool := (65 ≤ b && b ≤ 90) || (97 ≤ b && b ≤ 122)

private def nameGroup : List UInt8 → Nat
  | [] => 0
  | [46] => 1
  | [46, 46] => 2
  | 46 :: _ => 3
  | _ => 4

/-- Remove trailing extensions like .tar.gz, keeping at least one byte.
An extension starts with a letter or tilde and can also contain digits. -/
private def versionStem (name : List UInt8) : List UInt8 := Id.run do
  let mut rest := name.reverse
  repeat
    let (ext, stem) := rest.span fun b => isAlphaByte b || isDigitByte b || b == 126
    let 46 :: base := stem | break
    let some first := ext.getLast? | break
    if base.isEmpty || isDigitByte first then break
    rest := base
  return rest.reverse

/-- Tilde precedes the end of a version. Letters precede punctuation. -/
private def versionRank : Option UInt8 → Nat
  | none => 1
  | some b =>
    if b == 126 then 0 else if isDigitByte b then 2
    else if isAlphaByte b then b.toNat else b.toNat + 256

private def compareRuns (a b : List UInt8) : Ordering := Id.run do
  let mut xs := a
  let mut ys := b
  while !xs.isEmpty || !ys.isEmpty do
    if xs.head?.any (fun c => !isDigitByte c) || ys.head?.any (fun c => !isDigitByte c) then
      let order := compare (versionRank xs.head?) (versionRank ys.head?)
      if order != .eq then return order
      xs := xs.tail
      ys := ys.tail
    else
      let (lhs, moreX) := xs.span isDigitByte
      let (rhs, moreY) := ys.span isDigitByte
      let x := lhs.dropWhile (· == 48)
      let y := rhs.dropWhile (· == 48)
      if x.length != y.length then return compare x.length y.length
      let order := compare x y
      if order != .eq then return order
      xs := moreX
      ys := moreY
  return .eq

/-- Compare version stems first. A stem tie brings the file extensions back into play. -/
def version (a b : List UInt8) : Ordering := Id.run do
  let group := compare (nameGroup a) (nameGroup b)
  if group != .eq then return group
  let x := versionStem a
  let y := versionStem b
  let order := compareRuns x y
  if order != .eq || (a.length == x.length && b.length == y.length) then return order
  return compareRuns a b

#guard version "v009".toUTF8.toList "v9".toUTF8.toList == .eq
#guard version "v2~rc1".toUTF8.toList "v2".toUTF8.toList == .lt
#guard version "v2.tar.gz".toUTF8.toList "v2.1".toUTF8.toList == .lt
#guard version "..".toUTF8.toList ".a".toUTF8.toList == .lt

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
