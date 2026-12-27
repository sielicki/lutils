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
private def alignedHunk (prev : Position) (a b : Span) : Option Hunk :=
  if prev.src ≤ a.start ∧ prev.dst + (a.start - prev.src) = b.start then
    some { pos := ⟨a.start, b.start⟩, stop := ⟨a.start + a.count, b.start + b.count⟩ }
  else none

def beginHunk (size : Nat) (prev : Position) (a b : Span) : Option Hunk :=
  if a.start + a.count ≤ size then alignedHunk prev a b else none

/-- An accepted hunk advances monotonically, fits the source and changes
the cumulative line offset by exactly the inserted minus removed count. -/
theorem hunk_alignment (size : Nat) (prev : Position) (a b : Span) (h : Hunk)
    (ok : beginHunk size prev a b = some h) :
    prev.src ≤ h.pos.src ∧ prev.dst ≤ h.pos.dst ∧ h.stop.src ≤ size ∧
      h.stop.dst + prev.src + a.count = h.stop.src + prev.dst + b.count := by
  unfold beginHunk alignedHunk at ok
  split at ok <;> try contradiction
  split at ok
  next valid =>
    have eq := Option.some.inj ok
    subst h
    dsimp
    omega
  next => contradiction

inductive Policy where
  | strict | forward | force
  deriving BEq

private def parseHeader (size : Nat) (prev : Position) (header : String) (policy : Policy) :
    Except String Hunk := do
  let "@@" :: left :: right :: "@@" :: _ := wordsOf header | throw "invalid hunk header"
  let a ← parseSpan left "-"
  let b ← parseSpan right "+"
  -- Under -N the old file can be larger than today's input. Check the actual
  -- gap and every line of the selected side against the physical cursor.
  let candidate := if policy == .forward then alignedHunk prev a b else beginHunk size prev a b
  let some h := candidate | throw "inconsistent hunk positions"
  if h.pos == h.stop then throw "empty change"
  return h

inductive Outcome where
  | updated (lines : Array String)
  | rejected (diagnostic : String)
  deriving BEq

private structure Candidate where
  start : Position
  hunk : Hunk
  oldMatches : Bool := true
  newMatches : Bool := true
  insertionFirst : Bool := false
  rows : Array String := #[]

private inductive Scan where
  | header (prev : Position)
  | body (candidate : Candidate)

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

private def Candidate.consume (c : Candidate) (source : Array String) (cursor : Nat)
    (policy : Policy) (kind : Marker) (row text : String) : Except String Candidate := do
  let h := c.hunk
  let pos := kind.advance h.pos
  let oldMatches := c.oldMatches && (kind == .insertion ||
    source[cursor + (h.pos.src - c.start.src)]? == some text)
  if pos.src > h.stop.src || (policy == .strict && !oldMatches) then
    throw "source does not match hunk"
  if pos.dst > h.stop.dst then throw "extra result line"
  let newMatches := policy != .strict && c.newMatches && (kind == .deletion ||
    source[cursor + (h.pos.dst - c.start.dst)]? == some text)
  return { c with
    hunk := { h with pos, changed := h.changed || kind != .context }
    oldMatches, newMatches
    insertionFirst := c.insertionFirst || (!h.changed && kind == .insertion)
    rows := if policy == .strict then #[] else c.rows.push row }

private def Candidate.failure (c : Candidate) (index size : Nat) (reversed : Bool) : String :=
  let line := fun start stop : Nat => if start == stop then start else start + 1
  let a := line c.start.src c.hunk.stop.src
  let b := line c.start.dst c.hunk.stop.dst
  let warning := if reversed then s!"Possibly reversed hunk {index} at {size + 1}\n" else ""
  warning ++ s!"Hunk {index} FAILED {a}/{b}.\n" ++ unlinesOf c.rows.toList false

/-- Reconstruct only from actual rows and bounded source slices. A later invalid
hunk discards all earlier changes before the caller can write anything. -/
def applyHunks (source : Array String) (rows : List String) (policy : Policy) :
    Except String Outcome := do
  if rows.isEmpty then throw "missing hunk"
  let mut scan := Scan.header ⟨0, 0⟩
  let mut out := #[]
  -- The file may already contain insertions absent from the old line numbers.
  let mut cursor := 0
  let mut index := 0
  for row in rows do
    match scan with
    | .header prev =>
      let h ← parseHeader source.size prev row policy
      let start := cursor + (h.pos.src - prev.src)
      if start > source.size then throw "inconsistent hunk positions"
      out := out ++ source.extract cursor start
      cursor := start
      index := index + 1
      scan := .body { start := h.pos, hunk := h }
    | .body candidate =>
      let kind ← parseMarker row
      let text := (row.drop 1).copy
      let c ← candidate.consume source cursor policy kind row text
      out := kind.emit out text
      let h := c.hunk
      if h.pos != h.stop then
        scan := .body c
        continue
      unless h.changed do throw "empty change"
      -- BusyBox detects a reversed hunk at an insertion before the first
      -- deletion. Require the entire result, including all context, to match.
      let reversed := c.insertionFirst && c.newMatches
      if policy == .forward && reversed then
        cursor := cursor + (h.pos.dst - c.start.dst)
      else if !c.oldMatches || (policy == .force && reversed) then
        return .rejected (c.failure index source.size reversed)
      else
        cursor := cursor + (h.pos.src - c.start.src)
      scan := .header h.pos
  if let .body _ := scan then throw "truncated hunk"
  return .updated (out ++ source.extract cursor source.size)

def checkHunks (source : Array String) (rows : List String) : Except String (Array String) := do
  match ← applyHunks source rows .strict with
  | .updated result => return result
  | .rejected message => throw message

#guard (applyHunks #["a", "x", "b", "gap", "c"]
    ["@@ -1,2 +1,3 @@", " a", "+x", " b", "@@ -4 +5 @@", "-c", "+C"] .forward).toOption ==
  some (.updated #["a", "x", "b", "gap", "C"])
#guard (applyHunks #["first", "added", "bridge"]
    ["@@ -1,4 +1,3 @@", " first", "+added", " bridge", "-x", "-y"] .forward).toOption ==
  some (.updated #["first", "added", "bridge"])
#guard (applyHunks #["first", "added", "bridge", "tail"]
    ["@@ -1,4 +1,3 @@", " first", "+added", " bridge", "-x", "-y", "@@ -5 +4 @@", "-tail", "+end"]
    .forward).toOption == some (.updated #["first", "added", "bridge", "end"])
#guard match applyHunks #["a", "x", "wrong"] ["@@ -1,2 +1,3 @@", " a", "+x", " b"] .forward with
  | .ok (.rejected _) => true
  | _ => false
#guard match applyHunks #["a", "x", "b"] ["@@ -1,2 +1,3 @@", " a", "+x", " b"] .force with
  | .ok (.rejected _) => true
  | _ => false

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
