-- SPDX-License-Identifier: Apache-2.0
/- Bytewise version comparison shared by sort and directory listings. -/
import Lutils.Shared.Ascii

namespace Lutils.SortOrder

private def dot := '.'.toNat.toUInt8
private def tilde := '~'.toNat.toUInt8

-- Constructor order is the version sort precedence of special filenames.
private inductive NameGroup where
  | empty | currentDir | parentDir | hidden | ordinary
  deriving Ord

private def nameGroup : List UInt8 → NameGroup
  | [] => .empty
  | b :: rest =>
    if b != dot then .ordinary
    else if rest.isEmpty then .currentDir
    else if rest == [dot] then .parentDir
    else .hidden

/-- Remove trailing extensions like .tar.gz, keeping at least one byte.
An extension starts with a letter or tilde and can also contain digits. -/
private def versionStem (name : List UInt8) : List UInt8 := Id.run do
  let mut rest := name.reverse
  repeat
    let (ext, stem) := rest.span fun b => Ascii.isAlpha b || Ascii.isDigit b || b == tilde
    let sep :: base := stem | break
    let some first := ext.getLast? | break
    if sep != dot || base.isEmpty || Ascii.isDigit first then break
    rest := base
  return rest.reverse

/-- Compare classes in constructor order. Letters and punctuation retain
their byte order internally. Two digit runs are compared numerically below. -/
private inductive VersionRank where
  | tilde | endOfName | digit | letter (b : UInt8) | other (b : UInt8)
  deriving Ord

private def versionRank : Option UInt8 → VersionRank
  | none => .endOfName
  | some b =>
    if b == tilde then .tilde
    else if Ascii.isDigit b then .digit
    else if Ascii.isAlpha b then .letter b
    else .other b

private def significantDigits (digits : List UInt8) : List UInt8 :=
  digits.dropWhile (· == '0'.toNat.toUInt8)

private def compareRuns (a b : List UInt8) : Ordering := Id.run do
  let mut xs := a
  let mut ys := b
  while !xs.isEmpty || !ys.isEmpty do
    if xs.head?.any (fun c => !Ascii.isDigit c) || ys.head?.any (fun c => !Ascii.isDigit c) then
      let order := compare (versionRank xs.head?) (versionRank ys.head?)
      if order != .eq then return order
      xs := xs.tail
      ys := ys.tail
    else
      let (lhs, moreX) := xs.span Ascii.isDigit
      let (rhs, moreY) := ys.span Ascii.isDigit
      let x := significantDigits lhs
      let y := significantDigits rhs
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
#guard version ".".toUTF8.toList "..".toUTF8.toList == .lt
#guard version ".z".toUTF8.toList "a".toUTF8.toList == .lt
#guard version "v1".toUTF8.toList "vA".toUTF8.toList == .lt
#guard version "vz".toUTF8.toList "v!".toUTF8.toList == .lt
#guard version [128] [255] == .lt

end Lutils.SortOrder
