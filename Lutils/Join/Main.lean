-- SPDX-License-Identifier: Apache-2.0
/- Merge sorted records, streaming each matching pair to the output. -/
import Lutils.Join.Options
import Lutils.Shared.ProofGuard
import Lutils.Shared.TextApplet

namespace Lutils

namespace Join

/-- Select a one-based key. A missing column leaves all fields in the row. -/
def selectField (fields : List String) (field : Nat) : String × List String :=
  let (before, rest) := fields.splitAt (field - 1)
  (rest.headD "", before ++ rest.tail)

theorem selectField_at (before after : List String) (key : String) :
    selectField (before ++ key :: after) (before.length + 1) = (key, before ++ after) := by
  simp [selectField]

def fields (sep : String) (field : Nat) (line : String) : String × List String :=
  selectField (if sep.isEmpty then wordsOf line else line.splitOn sep) field

structure Row where
  key : String
  other : Array String
  line : String
  number : Nat

private def rows (sep : String) (field : Nat) (lines : List String) : List Row :=
  (lines.zipIdx 1).map fun (line, number) =>
    let (key, other) := fields sep field line
    ⟨key, other.toArray, line, number⟩

/-- A format column addresses the original record, including the key column. -/
private def Row.column (row : Row) (keyField n : Nat) : String :=
  if n == keyField then row.key
  else row.other[n - (if n < keyField then 1 else 2)]?.getD ""

private def width (row : Option Row) : Nat :=
  (row.map (·.other.size)).getD 0

private def padded (row : Option Row) (count : Nat) : List String :=
  let other := (row.map (·.other)).getD #[]
  if count < other.size then (other.extract 0 count).toList
  else other.toList ++ List.replicate (count - other.size) ""

private def render (opts : Options) (leftWidth rightWidth : Nat)
    (left right : Option Row) : String :=
  let key := ((left <|> right).map (·.key)).getD ""
  let output : List String := match opts.format with
    | .natural => key :: (padded left (width left) ++ padded right (width right))
    | .autoWidth => key :: (padded left leftWidth ++ padded right rightWidth)
    | .selected columns => columns.map fun (col : Column) =>
      match col with
      | .key => key
      | .left n => (left.map (·.column opts.leftField n)).getD ""
      | .right n => (right.map (·.column opts.rightField n)).getD ""
  let delim := if opts.sep.isEmpty then " " else opts.sep
  delim.intercalate (output.map (fun s => if s.isEmpty then opts.filler else s)) ++ "\n"

/-- A matching run ends at the first different key, even with order checking disabled. -/
def splitRun (key : String) (input : List Row) : List Row × List Row :=
  input.span (·.key == key)

/-- Every duplicate belongs to the run, in order, and no later rows are consumed. -/
theorem splitRun_exact (key : String) (front rest : List Row)
    (same : ∀ r ∈ front, r.key = key) (stop : ∀ r ∈ rest.head?, r.key ≠ key) :
    splitRun key (front ++ rest) = (front, rest) := by
  let p := fun r : Row => r.key == key
  have loop (acc : List Row) :
      List.span.loop p (front ++ rest) acc = (acc.reverse ++ front, rest) := by
    revert same
    induction front generalizing acc with
    | nil =>
      intro _
      cases rest with
      | nil => simp [List.span.loop]
      | cons r rs =>
        have h : p r = false := beq_false_of_ne (stop r (by simp))
        simp [List.span.loop, h]
    | cons r rs ih =>
      intro hall
      have h : p r = true := by simp [p, hall r (by simp)]
      have tail : ∀ x ∈ rs, x.key = key := fun x hx => hall x (by simp [hx])
      simp [List.span.loop, h, ih (r :: acc) tail]
  simpa [splitRun, List.span, p] using loop []

#guard_proofs selectField_at, splitRun_exact

private structure Step where
  left : List Row
  right : List Row
  nextLeft : List Row
  nextRight : List Row

-- Unequal heads advance one row. Equal heads advance both complete runs.
private def step (left right : List Row) : Step :=
  match left, right with
  | [], [] => ⟨[], [], [], []⟩
  | a :: ls, [] => ⟨[a], [], ls, []⟩
  | [], b :: rs => ⟨[], [b], [], rs⟩
  | a :: ls, b :: rs =>
    match compare a.key b.key with
    | .lt => ⟨[a], [], ls, right⟩
    | .gt => ⟨[], [b], left, rs⟩
    | .eq =>
      let (xs, moreLeft) := splitRun a.key ls
      let (ys, moreRight) := splitRun b.key rs
      ⟨a :: xs, b :: ys, moreLeft, moreRight⟩

private def inversion (path : String) (group rest : List Row) : Option String := do
  let prev ← group.head?
  let next ← rest.head?
  guard (next.key < prev.key)
  return s!"{path}:{next.number}: is not sorted: {next.line}"

/-- The output product can be much larger than either input. Emit it one pair at a time. -/
@[specialize] private def merge [Monad m] (opts : Options) (left right : List Row)
    (emit warn : String → m Unit) : m UInt32 := do
  let format := render opts (width left.head?) (width right.head?)
  let mut xs := left
  let mut ys := right
  if opts.header && (!xs.isEmpty || !ys.isEmpty) then
    emit (format xs.head? ys.head?)
    xs := xs.tail
    ys := ys.tail
  let mut seenUnpaired := false
  let mut warnedLeft := false
  let mut warnedRight := false
  while !xs.isEmpty || !ys.isEmpty do
    let s := step xs ys
    let matched := !s.left.isEmpty && !s.right.isEmpty
    -- A single row is printed before reading ahead. For a matching group we
    -- read ahead on both sides before printing any of its pairs.
    if !matched && (if s.left.isEmpty then opts.unpairedRight else opts.unpairedLeft) then
      emit (format s.left.head? s.right.head?)
    if opts.order == .check || (opts.order == .normal && seenUnpaired) then
      if !warnedLeft then
        if let some msg := inversion opts.first s.left s.nextLeft then
          warn msg
          if opts.order == .check then return exitFail
          warnedLeft := true
      if !warnedRight then
        if let some msg := inversion opts.second s.right s.nextRight then
          warn msg
          if opts.order == .check then return exitFail
          warnedRight := true
    if matched then
      if opts.paired then
        for x in s.left do
          for y in s.right do emit (format (some x) (some y))
    else if !xs.isEmpty && !ys.isEmpty then seenUnpaired := true
    xs := s.nextLeft
    ys := s.nextRight
  if warnedLeft || warnedRight then
    warn "input is not in sorted order"
    return exitFail
  return exitOk

private def sample (args left right : List String) : UInt32 × String := Id.run do
  let .ok opts := parse (args ++ ["a", "b"]) | return (exitFail, "")
  let collect (s : String) : StateM String Unit := modify (· ++ s)
  return (merge opts (rows opts.sep opts.leftField left) (rows opts.sep opts.rightField right)
    collect collect).run ""

#guard fields "" 2 "  a\t key  b " == ("key", ["a", "b"])
#guard fields ":" 3 "only:two" == ("", ["only", "two"])
#guard sample ["-t:"] ["k::left"] ["k:right:"] == (exitOk, "k::left:right:\n")
#guard sample [] ["k 1", "k 2"] ["k a", "k b"] == (exitOk, "k 1 a\nk 1 b\nk 2 a\nk 2 b\n")
#guard sample ["-a1", "-a2", "-eX", "-oauto"] ["a 1", "b 2"] ["b 3", "c 4"] ==
  (exitOk, "a 1 X\nb 2 3\nc X 4\n")
#guard sample ["-v2", "-e?", "-o0,1.2,2.2"] ["a L"] ["a R", "b S"] == (exitOk, "b ? S\n")
#guard sample ["--header", "--check-order"] ["id L", "a 1", "c 2", "b 3"] ["key R", "a 4"] ==
  (exitFail, "id L R\na 1 4\na:4: is not sorted: b 3")

end Join

def runJoin : Applet := TextApplet.run
    "join [-a N] [-v N] [-e STRING] [-o FORMAT] [-t SEP] [-1 N] [-2 N] [-j N] [--header] [--check-order|--nocheck-order] FILE1 FILE2"
    fun args => do
  let opts ← IO.ofExcept (Join.parse args)
  let left := Join.rows opts.sep opts.leftField (linesOf (← readOperandText opts.first)).1
  let right := Join.rows opts.sep opts.rightField (linesOf (← readOperandText opts.second)).1
  Join.merge opts left right putStr (reportError "join")

/-- Standalone entry point for `join`. -/
abbrev JoinApplet := AppletTag "join" runJoin

end Lutils
