-- SPDX-License-Identifier: Apache-2.0
/- Bytewise version comparison shared by sort and directory listings. -/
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

end Lutils.SortOrder
