-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
import Std.Data.HashMap.Basic
import Lutils.Diff.Bounds
import Lutils.Shared.Cli
import Lutils.Shared.Common

namespace Lutils
namespace Diff3

structure Names where
  left : String
  base : String
  right : String
  deriving DecidableEq

inductive Command where
  | help
  | version
  | merge (files labels : Names)
  | edit (files : Names) (overlapOnly merged : Bool)
  deriving DecidableEq

open scoped TextApplet in
def parse (args : List String) : Except String Command := do
  let opts ← cli% args ["-m", "--merge", "-e", "--ed", "-x", "--overlap-only",
    "-me", "-em", "-mx", "-xm", "--help", "--version", "-L" : required, "--label" : required]
  match scanMetaFlags opts.flags.reverse with
  | .help => return .help
  | .version => return .version
  | .none => pure ()
  let [left, base, right] := opts.operands | throw "expected three files"
  let files := Names.mk left base right
  let labels := opts.options.reverse.map Prod.snd
  if labels.length > 3 then throw "too many labels"
  let modes := opts.flags.filter fun f => f != "-m" && f != "--merge"
  if !modes.isEmpty then
    unless modes.length == 1 && labels.isEmpty do throw "incompatible options"
    let overlapOnly := ["-x", "--overlap-only", "-mx", "-xm"].any opts.has
    let merged := ["-m", "--merge", "-me", "-em", "-mx", "-xm"].any opts.has
    return .edit files overlapOnly merged
  unless opts.has "-m" || opts.has "--merge" do throw "expected -m, -e or -x"
  return .merge files
    ⟨(labels[0]?).getD left, (labels[1]?).getD base, (labels[2]?).getD right⟩

def inputLines (bytes : ByteArray) : Except String (Array String) := do
  let some text := String.fromUTF8? bytes | throw "expected UTF-8 text"
  let (lines, terminated) := linesOf text
  unless text.isEmpty || terminated do throw "expected newline-terminated input"
  return lines.toArray

/-- Use the changed side or the common edit, for whole files and for aligned lines. -/
def resolve [BEq α] (left base right : α) : Option α :=
  if left == base then some right
  else if right == base || left == right then some left
  else none

/-- Resolution selects exactly the one-sided or shared edit. Distinct edits conflict. -/
theorem resolve_spec [BEq α] [LawfulBEq α] (left base right : α) :
    let chosen := resolve left base right
    (∀ result, chosen = some result ↔
      (left = base ∧ right = result) ∨ (right = base ∧ left = result) ∨
      (left = right ∧ left = result)) ∧
    (chosen = none ↔ left ≠ base ∧ right ≠ base ∧ left ≠ right) := by
  unfold resolve
  split
  next unchanged =>
    have same := eq_of_beq unchanged
    subst left
    by_cases rightSame : right = base
    · subst right; simp
    · simp [rightSame, Ne.symm rightSame]
  next changed =>
    rw [beq_iff_eq] at changed
    split
    next agree =>
      simp only [Bool.or_eq_true, beq_iff_eq] at agree
      rcases agree with rfl | rfl <;> simp [changed]
    next disagree =>
      simp only [Bool.or_eq_true, beq_iff_eq] at disagree
      have rightChanged : right ≠ base := fun eq => disagree (.inl eq)
      have distinct : left ≠ right := fun eq => disagree (.inr eq)
      simp [changed, rightChanged, distinct]

inductive Plan where
  | whole (lines : Array String)
  | aligned
  deriving DecidableEq

/-- A one-sided edit can change the number of lines. Only alignment requires equal sizes. -/
def plan (left base right : Array String) : Except String Plan := do
  if let some chosen := resolve left base right then return .whole chosen
  unless left.size == base.size && base.size == right.size do
    throw "simultaneous insertions and deletions are unsupported"
  return .aligned

def conflictLines (labels : Names) (left base right : String) : List String :=
  [s!"<<<<<<< {labels.left}", left, s!"||||||| {labels.base}", base,
    "=======", right, s!">>>>>>> {labels.right}"]

/-- Only take changes from the right that the left has not already incorporated. -/
def selected [BEq α] (overlapOnly : Bool) (left base right : α) : Bool :=
  (!overlapOnly || left != base) && right != base && left != right

/-- The overlap-only mode takes exactly the hunks that ordinary resolution cannot choose. -/
theorem selected_overlap [BEq α] [LawfulBEq α] (left base right : α) :
    selected true left base right = true ↔ resolve left base right = none := by
  rw [(resolve_spec left base right).2]
  simp [selected, and_assoc]

/-- The shortest side prefix that can match a subsequence of a given length.
The path shares its tail with a shorter chain. -/
private structure Chain where
  lastSide : Nat
  pairs : List (Nat × Nat)

/-- First chain ending at or beyond the candidate side line. -/
private def lowerBound (chains : Array Chain) (line lo hi : Nat) (bound : hi ≤ chains.size) : Nat :=
  if _ : lo < hi then
    let mid := (lo + hi) / 2
    have before : mid < hi := by omega
    let chain := chains[mid]'(Nat.lt_of_lt_of_le before bound)
    if chain.lastSide < line then
      lowerBound chains line (mid + 1) hi bound
    else
      lowerBound chains line lo mid (Nat.le_trans (Nat.le_of_lt before) bound)
  else lo
termination_by hi - lo
decreasing_by all_goals omega

/-- Hunt–Szymanski line alignment. Visit the matching side indices in decreasing
order so two matches for the same base line can never extend one another.
Only the unmatched middle needs a position index. -/
private def retained (base side : Array String) : Array (Option Nat) := Id.run do
  let (start, shared) := Diff.bounds base side
  let mut positions : Std.HashMap String (List Nat) := {}
  for h : j in [start:side.size - shared] do
    let line := side[j]'(Nat.lt_of_lt_of_le h.upper (Nat.sub_le ..))
    positions := positions.insert line (j :: positions.getD line [])
  let mut chains : Array Chain := #[]
  for h : i in [start:base.size - shared] do
    let line := base[i]'(Nat.lt_of_lt_of_le h.upper (Nat.sub_le ..))
    for j in positions.getD line [] do
      let k := lowerBound chains j 0 chains.size (Nat.le_refl _)
      if chains[k]?.map Chain.lastSide == some j then continue
      let prev := if k == 0 then [] else (chains[k - 1]?.map Chain.pairs).getD []
      let chain : Chain := ⟨j, (i, j) :: prev⟩
      if k == chains.size then chains := chains.push chain
      else chains := chains.setIfInBounds k chain
  let mut indices : Array (Option Nat) := Array.replicate base.size none
  for i in [:start] do
    indices := indices.setIfInBounds i (some i)
  if let some chain := chains.back? then
    for (i, j) in chain.pairs do
      indices := indices.setIfInBounds i (some j)
  for k in [:shared] do
    indices := indices.setIfInBounds (base.size - shared + k) (some (side.size - shared + k))
  -- The sentinel closes the last hunk, including trailing insertions.
  return indices.push (some side.size)

#guard retained #[] #["a"] == #[some 1]
#guard retained #["a", "b"] #[] == #[none, none, some 0]
#guard retained #["a", "a"] #["a", "a", "a"] == #[some 0, some 1, some 3]
#guard retained #["A", "x", "y", "x", "Z"] #["B", "x", "x", "T", "Z"] ==
  #[none, some 1, none, some 2, some 4, some 5]

/-- Replace a half-open interval of the original left file. -/
private structure Edit where
  start : Nat
  stop : Nat
  lines : Array String

/-- Lines retained by both sides separate hunks. This groups adjacent edits
and tracks the original left addresses even after insertions or deletions. -/
private def edits (overlapOnly : Bool) (left base right : Array String) : Array Edit := Id.run do
  unless selected overlapOnly left base right do return #[]
  let mut changes : Array Edit := #[]
  let mut l := 0
  let mut b := 0
  let mut r := 0
  for a in retained base left, c in retained base right, i in [:base.size + 1] do
    let some lEnd := a | continue
    let some rEnd := c | continue
    if l < lEnd || b < i || r < rEnd then
      let replacement := right.extract r rEnd
      if selected overlapOnly (left.extract l lEnd) (base.extract b i) replacement then
        changes := changes.push (Edit.mk l lEnd replacement)
    l := lEnd + 1
    b := i + 1
    r := rEnd + 1
  return changes

private def edRange (start stop : Nat) : String :=
  if start + 1 == stop then toString stop else s!"{start + 1},{stop}"

/-- Double leading periods so a literal period cannot terminate ed input.
The substitution then restores just the newly inserted lines. -/
private def Edit.script (e : Edit) : Array String := Id.run do
  if e.lines.isEmpty then return #[edRange e.start e.stop ++ "d"]
  let command := if e.start == e.stop then s!"{e.start}a" else edRange e.start e.stop ++ "c"
  let mut out := #[command]
  let mut escaped := false
  for line in e.lines do
    if line.startsWith "." then
      escaped := true
      out := out.push ("." ++ line)
    else out := out.push line
  out := out.push "."
  if escaped then out := out.push (edRange e.start (e.start + e.lines.size) ++ "s/^\\.//")
  return out

#guard parse ["--merge", "-L", "--help", "--label=old", "--", "-left", "b", "r"] =
  .ok (.merge ⟨"-left", "b", "r"⟩ ⟨"--help", "old", "r"⟩)
#guard parse ["-m", "-La", "-Lb", "-Lc", "-Ld", "l", "b", "r"] = .error "too many labels"
#guard parse ["--version", "--help"] = .ok .version
#guard parse ["--help", "-L"] = .error "missing value for -L"
#guard inputLines ByteArray.empty = .ok #[]
#guard inputLines "last".toUTF8 = .error "expected newline-terminated input"
#guard inputLines (ByteArray.mk #[255]) = .error "expected UTF-8 text"
#guard plan #["a", "extra"] #["a"] #["a"] = .ok (.whole #["a", "extra"])
#guard plan #["L", "b"] #["a", "b"] #["a", "R"] = .ok .aligned
#guard plan #[] #["a"] #["b"] = .error "simultaneous insertions and deletions are unsupported"
#guard conflictLines ⟨"mine", "old", "theirs"⟩ "L" "B" "R" ==
  ["<<<<<<< mine", "L", "||||||| old", "B", "=======", "R", ">>>>>>> theirs"]
#guard parse ["-e", "-x", "l", "b", "r"] = .error "incompatible options"
#guard parse ["-x", "-Lmine", "l", "b", "r"] = .error "incompatible options"
#guard (edits false #["a", "old"] #["a", "old"] #[".", "a"]).reverse.map Edit.script ==
  #[#["2d"], #["0a", "..", ".", "1s/^\\.//"]]
#guard (edits true #["mine", "a", "old"] #["base", "a", "old"]
  #["theirs", "a", "new"]).map Edit.script == #[#["1c", "theirs", "."]]

private def readInput (name : String) : IO (Array String) := do
  IO.ofExcept (inputLines (← readOperandBytes name))

private def edit (files : Names) (overlapOnly merged : Bool) : IO UInt32 := do
  let left ← readInput files.left
  let base ← readInput files.base
  let right ← readInput files.right
  let changes := edits overlapOnly left base right
  if merged then
    let mut pos := 0
    for hunk in changes do
      for line in left.extract pos hunk.start do IO.println line
      for line in hunk.lines do IO.println line
      pos := hunk.stop
    for line in left.extract pos left.size do IO.println line
  else
    -- Apply later edits first so earlier addresses remain valid.
    for hunk in changes.reverse do
      for line in hunk.script do IO.println line
  return exitOk

private def merge (files labels : Names) : IO UInt32 := do
  let left ← readInput files.left
  let base ← readInput files.base
  let right ← readInput files.right
  match ← IO.ofExcept (plan left base right) with
  | .whole lines =>
    for line in lines do IO.println line
    return exitOk
  | .aligned =>
    let mut conflict := false
    for a in left, b in base, c in right do
      if let some line := resolve a b c then IO.println line
      else
        for line in conflictLines labels a b c do IO.println line
        conflict := true
    return if conflict then exitFail else exitOk

end Diff3

/-- Merge aligned lines with optional labels, or select unmerged edits from the right. -/
def runDiff3 : Applet := fun prog args => do
  let usage := "diff3 [-m|--merge] [-e|--ed|-x|--overlap-only] [-L LABEL|--label=LABEL]... LEFT BASE RIGHT"
  try
    match ← IO.ofExcept (Diff3.parse args) with
    | .help => helpAndExit prog usage
    | .version => versionAndExit prog
    | .merge files labels => Diff3.merge files labels
    | .edit files overlapOnly merged => Diff3.edit files overlapOnly merged
  catch e =>
    reportError prog (describeError e)
    return exitUsage

/-- Standalone entry point for `diff3`. -/
abbrev Diff3Applet := AppletTag "diff3" runDiff3

end Lutils
