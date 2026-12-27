-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils

/-- Parse an unsigned util-linux size, checking the 64-bit bound before and
after scaling. Bare units and iB use powers of 1024, B uses powers of 1000. -/
def parseUtilLinuxSize (raw : String) : Except String Nat := do
  let invalid := "Invalid argument"
  let overflow := "Numerical result out of range"
  let chars := raw.toList.dropWhile isAsciiSpace
  let chars := if chars.head? == some '+' then chars.drop 1 else chars
  let (radix, body) : Nat × List Char := match chars with
    | '0' :: 'x' :: rest | '0' :: 'X' :: rest => (16, rest)
    | '0' :: _ => (8, chars)
    | _ => (10, chars)
  let alphabet := "0123456789abcdef".toList
  let (digits, rest) := body.span fun c => alphabet.idxOf c.toLower < radix
  if digits.isEmpty then throw invalid
  let mut value := 0
  for c in digits do
    value := value * radix + alphabet.idxOf c.toLower
    if value >= UInt64.size then throw overflow
  if rest.isEmpty then return value
  let (fraction, unit) := match rest with
    | '.' :: tail => tail.span Char.isDigit
    | _ => ([], rest)
  let letter :: ending := unit | throw invalid
  let some power := "kmgtpezy".toList.idxOf? letter.toLower | throw invalid
  let base : Nat ← match ending with
    | [] | ['i', 'B'] | ['i', 'b'] => pure 1024
    | ['B'] | ['b'] => pure 1000
    | _ => throw invalid
  let scale := base ^ (power + 1)
  -- Bound intermediate numbers even for arbitrarily long fractional parts.
  let significant := fraction.dropWhile (· == '0')
  if significant.length > 20 then throw overflow
  let frac := (String.ofList significant).toNat?.getD 0
  if frac >= UInt64.size then throw overflow
  let numerator := frac * scale
  let extra := if fraction.length > (toString numerator).length then 0
    else numerator / 10 ^ fraction.length
  let total := value * scale + extra
  if total >= UInt64.size then throw overflow
  return total

#guard (parseUtilLinuxSize "010").toOption == some 8
#guard (parseUtilLinuxSize "0x10").toOption == some 16
#guard (parseUtilLinuxSize "1.5KiB").toOption == some 1536
#guard (parseUtilLinuxSize "2KB").toOption == some 2000
#guard (parseUtilLinuxSize "18446744073709551616").toOption.isNone

end Lutils
