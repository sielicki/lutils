-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextArgs
import Lutils.Shared.Common

namespace Lutils.Patch

structure Span where
  start : Nat
  count : Nat
  deriving BEq

/-- A nonempty range names its first line. An empty range names the gap
after that line. Both become zero-based offsets. -/
private def parseSpan (raw sign : String) : Except String Span := do
  unless raw.startsWith sign do throw "invalid hunk range"
  let (line, count) ← match (raw.drop 1).copy.splitOn "," with
    | [n] => pure (n, 1)
    | [n, len] => do pure (n, ← TextApplet.parseNatural len)
    | _ => throw "invalid hunk range"
  let start ← TextApplet.parseNatural line
  if start == 0 && count != 0 then throw "invalid hunk start"
  return ⟨if count == 0 then start else start - 1, count⟩

structure Position where
  src : Nat
  dst : Nat
  deriving BEq

structure Hunk where
  pos : Position
  stop : Position
  changed : Bool := false

/-- Both files have the same number of untouched lines between hunks. -/
def beginHunk (size : Nat) (prev : Position) (a b : Span) : Option Hunk :=
  if prev.src ≤ a.start ∧ a.start + a.count ≤ size ∧
      prev.dst + (a.start - prev.src) = b.start then
    some { pos := ⟨a.start, b.start⟩, stop := ⟨a.start + a.count, b.start + b.count⟩ }
  else none

/-- An accepted hunk advances monotonically, fits the source and changes
the cumulative line offset by exactly the inserted minus removed count. -/
theorem hunk_alignment (size : Nat) (prev : Position) (a b : Span) (h : Hunk)
    (ok : beginHunk size prev a b = some h) :
    prev.src ≤ h.pos.src ∧ prev.dst ≤ h.pos.dst ∧ h.stop.src ≤ size ∧
      h.stop.dst + prev.src + a.count = h.stop.src + prev.dst + b.count := by
  unfold beginHunk at ok
  split at ok
  next valid =>
    have eq := Option.some.inj ok
    subst h
    dsimp
    omega
  next => contradiction

private def parseHeader (size : Nat) (prev : Position) (header : String) : Except String Hunk := do
  let "@@" :: left :: right :: "@@" :: _ := wordsOf header | throw "invalid hunk header"
  let a ← parseSpan left "-"
  let b ← parseSpan right "+"
  let some h := beginHunk size prev a b | throw "inconsistent hunk positions"
  if h.pos == h.stop then throw "empty change"
  return h

private inductive Scan where
  | header (prev : Position)
  | body (hunk : Hunk)

private def consume (source : Array String) (h : Hunk) (row : String) : Except String Scan := do
  let some kind := row.toList.head? | throw "missing hunk marker"
  unless [' ', '-', '+'].contains kind do throw "invalid hunk marker"
  let pos : Position := ⟨h.pos.src + (if kind == '+' then 0 else 1),
                         h.pos.dst + (if kind == '-' then 0 else 1)⟩
  if pos.src > h.stop.src || (kind != '+' && source[h.pos.src]? != some (row.drop 1).copy) then
    throw "source does not match hunk"
  if pos.dst > h.stop.dst then throw "extra result line"
  let changed := h.changed || kind != ' '
  if pos != h.stop then return .body { h with pos, changed }
  unless changed do throw "empty change"
  return .header pos

/-- Each input row advances the scan once, even for untrusted hunk lengths. -/
def checkHunks (source : Array String) (rows : List String) : Except String Unit := do
  if rows.isEmpty then throw "missing hunk"
  let mut scan := Scan.header ⟨0, 0⟩
  for row in rows do
    match scan with
    | .header prev => scan := .body (← parseHeader source.size prev row)
    | .body h => scan ← consume source h row
  if let .body _ := scan then throw "truncated hunk"

#guard (parseSpan "-3,0" "-").toOption == some ⟨3, 0⟩
#guard (parseSpan "+3" "+").toOption == some ⟨2, 1⟩
#guard (parseSpan "-0,1" "-").toOption.isNone
#guard (checkHunks #["a", "b"] ["@@ -0,0 +1 @@", "+new", "@@ -2 +2,0 @@", "-b"]).toOption.isSome
#guard (checkHunks #["a"] ["@@ -1 +1 @@", "-b", "+c"]).toOption.isNone
#guard (checkHunks #["a"] ["@@ -1 +1 @@", "-a"]).toOption.isNone
#guard (checkHunks #["a"] ["@@ -1 +1 @@", " a"]).toOption.isNone
#guard (checkHunks #["a"] ["@@ -0,0 +1 @@", "+new", "@@ -1 +1 @@", "-a", "+b"]).toOption.isNone

#guard match checkHunks #["a", "b"] ["@@ -1 +1 @@", "-a", "-b"] with
  | .error msg => msg == "source does not match hunk"
  | .ok _ => false
#guard match checkHunks #["a"] ["@@ -1 +1 @@", "+x", "+y"] with
  | .error msg => msg == "extra result line"
  | .ok _ => false

end Lutils.Patch
