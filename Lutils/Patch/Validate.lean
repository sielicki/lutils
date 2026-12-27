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

inductive Marker where
  | context | deletion | insertion
  deriving BEq

private def parseMarker (row : String) : Except String Marker :=
  if row.startsWith " " then .ok .context
  else if row.startsWith "-" then .ok .deletion
  else if row.startsWith "+" then .ok .insertion
  else if row.isEmpty then .error "missing hunk marker"
  else .error "invalid hunk marker"

def Marker.advance (kind : Marker) (p : Position) : Position :=
  match kind with
  | .context => ⟨p.src + 1, p.dst + 1⟩
  | .deletion => ⟨p.src + 1, p.dst⟩
  | .insertion => ⟨p.src, p.dst + 1⟩

/-- Every in-bounds body row strictly reduces the combined remaining line count,
including insertions and deletions at an empty range. -/
theorem Marker.advance_progress (kind : Marker) (p stop : Position)
    (src : (kind.advance p).src ≤ stop.src) (dst : (kind.advance p).dst ≤ stop.dst) :
    stop.src - (kind.advance p).src + (stop.dst - (kind.advance p).dst) <
      stop.src - p.src + (stop.dst - p.dst) := by
  cases kind <;> simp only [Marker.advance] at * <;> omega

def Marker.emit (kind : Marker) (out : Array String) (text : String) : Array String :=
  match kind with
  | .deletion => out
  | .context | .insertion => out.push text

/-- The reconstructed output stays aligned with the destination line of each step. -/
theorem Marker.emit_size (kind : Marker) (out : Array String) (text : String) (p : Position)
    (aligned : out.size = p.dst) :
    (kind.emit out text).size = (kind.advance p).dst := by
  cases kind <;> simp [Marker.emit, Marker.advance, aligned]

private def consume (source : Array String) (h : Hunk) (kind : Marker) (text : String) :
    Except String Scan := do
  let pos := kind.advance h.pos
  if pos.src > h.stop.src || (kind != .insertion && source[h.pos.src]? != some text) then
    throw "source does not match hunk"
  if pos.dst > h.stop.dst then throw "extra result line"
  let changed := h.changed || kind != .context
  if pos != h.stop then return .body { h with pos, changed }
  unless changed do throw "empty change"
  return .header pos

/-- Reconstruct only from actual rows and bounded source slices. A later invalid
hunk discards all earlier changes before the caller can write anything. -/
def checkHunks (source : Array String) (rows : List String) : Except String (Array String) := do
  if rows.isEmpty then throw "missing hunk"
  let mut scan := Scan.header ⟨0, 0⟩
  let mut out := #[]
  for row in rows do
    match scan with
    | .header prev =>
      let h ← parseHeader source.size prev row
      out := out ++ source.extract prev.src h.pos.src
      scan := .body h
    | .body h =>
      let kind ← parseMarker row
      let text := (row.drop 1).copy
      scan ← consume source h kind text
      out := kind.emit out text
  let .header prev := scan | throw "truncated hunk"
  return out ++ source.extract prev.src source.size

#guard (parseSpan "-3,0" "-").toOption == some ⟨3, 0⟩
#guard (parseSpan "+3" "+").toOption == some ⟨2, 1⟩
#guard (parseSpan "-0,1" "-").toOption.isNone
#guard (checkHunks #["a", "b"] ["@@ -1,2 +1,2 @@", " a", "-b", "+c"]).toOption == some #["a", "c"]
#guard (checkHunks #[] ["@@ -0,0 +1 @@", "+"]).toOption == some #[""]
#guard (checkHunks #[""] ["@@ -1 +0,0 @@", "-"]).toOption == some #[]
#guard (checkHunks #["a", "b", "c", "d", "e"]
    ["@@ -2 +2,2 @@", "-b", "+B", "+x", "@@ -4 +5 @@", "-d", "+D"]).toOption ==
  some #["a", "B", "x", "c", "D", "e"]
#guard (checkHunks #["a", "b"]
    ["@@ -1 +1 @@", "-a", "+A", "@@ -2 +2 @@", "-wrong", "+B"]).toOption.isNone
#guard match checkHunks #[] ["@@ -0,0 +1 @@", ""] with
  | .error msg => msg == "missing hunk marker"
  | .ok _ => false
#guard match checkHunks #["a"] ["@@ -1 +1 @@", "?a"] with
  | .error msg => msg == "invalid hunk marker"
  | .ok _ => false
#guard (checkHunks #["a", "b"] ["@@ -0,0 +1 @@", "+new", "@@ -2 +2,0 @@", "-b"]).toOption ==
  some #["new", "a"]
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
