-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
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
  deriving DecidableEq

open scoped TextApplet in
def parse (args : List String) : Except String Command := do
  let opts ← cli% args ["-m", "--merge", "--help", "--version", "-L" : required, "--label" : required]
  match scanMetaFlags opts.flags.reverse with
  | .help => return .help
  | .version => return .version
  | .none => pure ()
  unless opts.has "-m" || opts.has "--merge" do throw "expected -m or --merge"
  let [left, base, right] := opts.operands | throw "expected three files"
  let labels := opts.options.reverse.map Prod.snd
  if labels.length > 3 then throw "too many labels"
  return .merge ⟨left, base, right⟩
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

private def readInput (name : String) : IO (Array String) := do
  IO.ofExcept (inputLines (← readOperandBytes name))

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

/-- Usage: diff3 (-m|--merge) [-L LABEL | --label=LABEL]... LEFT BASE RIGHT
Merge aligned lines. Up to three labels replace the operand names in conflict
markers, in left, base, right order. -/
def runDiff3 : Applet := fun prog args => do
  let usage := "diff3 (-m|--merge) [-L LABEL | --label=LABEL]... LEFT BASE RIGHT"
  try
    match ← IO.ofExcept (Diff3.parse args) with
    | .help => helpAndExit prog usage
    | .version => versionAndExit prog
    | .merge files labels => Diff3.merge files labels
  catch e =>
    reportError prog (describeError e)
    return exitUsage

/-- Standalone entry point for `diff3`. -/
abbrev Diff3Applet := AppletTag "diff3" runDiff3

end Lutils
