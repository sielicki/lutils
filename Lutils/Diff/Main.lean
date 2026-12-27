-- SPDX-License-Identifier: Apache-2.0
/- Usage: diff [-ibwBZqr] [-u|-U N|-c|-C N|-y|-e|-n] [-W N] [-L NAME]... [-I REGEXP]... [-x GLOB]... FILE1 FILE2 -/
import Lutils.Diff.Options
import Lutils.Shared.DateFormat
import Lutils.Shared.Locale
import Lutils.Shared.SideBySide

namespace Lutils

private def diffRange (base n : Nat) : String :=
  if n == 0 then toString base
  else if n == 1 then toString (base + 1)
  else s!"{base + 1},{base + n}"

private def unifiedRange (start n : Nat) : String :=
  if n == 0 then s!"{start},0" else if n == 1 then toString (start + 1) else s!"{start + 1},{n}"

namespace Diff

/-- Count matching lines from either end, stopping at the first mismatch. -/
@[specialize] private def scan (same : Nat → Bool) (i : Nat) : Nat → Nat
  | 0 => i
  | n + 1 => if same i then scan same (i + 1) n else i

private theorem scan_spec (same : Nat → Bool) (i remaining : Nat) :
    let stop := scan same i remaining
    stop ≤ i + remaining ∧ ∀ j, i ≤ j → j < stop → same j = true := by
  induction remaining generalizing i with
  | zero => exact ⟨Nat.le_refl i, fun _ lo hi => (Nat.not_lt_of_ge lo hi).elim⟩
  | succ n ih =>
    simp only [scan]
    split
    next ok =>
      obtain ⟨bound, agree⟩ := ih (i + 1)
      refine ⟨by omega, ?_⟩
      intro j lo hi
      by_cases eq : i = j
      · exact eq ▸ ok
      exact agree j (by omega) hi
    next => exact ⟨by omega, fun _ lo hi => (Nat.not_lt_of_ge lo hi).elim⟩

def bounds (left right : Array String) : Nat × Nat :=
  let limit := min left.size right.size
  let beginAt := scan (fun i => left[i]? == right[i]?) 0 limit
  let shared := scan (fun i => left[left.size - 1 - i]? == right[right.size - 1 - i]?)
    0 (limit - beginAt)
  (beginAt, shared)

/-- The skipped prefix and suffix never overlap and all skipped keys agree. -/
theorem bounds_spec (left right : Array String) :
    let (beginAt, shared) := bounds left right
    beginAt + shared ≤ min left.size right.size ∧
    (∀ i, i < beginAt → left[i]? = right[i]?) ∧
    ∀ i, i < shared → left[left.size - 1 - i]? = right[right.size - 1 - i]? := by
  let limit := min left.size right.size
  obtain ⟨front, before⟩ := scan_spec (fun i => left[i]? == right[i]?) 0 limit
  obtain ⟨back, after⟩ := scan_spec (fun i => left[left.size - 1 - i]? == right[right.size - 1 - i]?)
    0 (limit - (bounds left right).1)
  dsimp [bounds, limit] at front back ⊢
  exact ⟨by omega, fun i hi => eq_of_beq (before i (Nat.zero_le i) hi),
    fun i hi => eq_of_beq (after i (Nat.zero_le i) hi)⟩

structure Region where
  start : Nat
  shared : Nat
  ignored : Bool

/-- Preserve the original line positions even when ignored changes should
be shown as common lines in side-by-side or custom output. -/
def region (opts : Options) (left right : Array String) : Region :=
  let keys := fun (lines : Array String) =>
    if opts.space == .keep && !opts.ignoreCase then lines else lines.map opts.key
  let a := keys left
  let b := keys right
  if a == b then ⟨left.size, 0, true⟩ else
  let (start, shared) := bounds a b
  let ignored := fun (lines : Array String) =>
    (lines.extract start (lines.size - shared)).all opts.ignores
  ⟨start, shared, (opts.blanks || !opts.ignored.isEmpty) && ignored left && ignored right⟩

end Diff

/-- Stream the hunk in order without buffering its formatted contents. -/
@[specialize] private def diffText [Monad m] (emit : String → m Unit)
    (left right : Array String) (region : Diff.Region) (opts : Diff.Options) : m Unit := do
  let beginAt := region.start
  let shared := region.shared
  let removed := left.size - beginAt - shared
  let added := right.size - beginAt - shared
  let changed := removed > 0 && added > 0
  let kind := if removed == 0 then "a" else if added == 0 then "d" else "c"
  let start := beginAt - opts.width
  let after := min opts.width shared
  let context := min opts.width beginAt + after
  let block (lines : Array String) (first stop : Nat) (mark : String) : m Unit := do
    for line in lines.extract first stop do
      let ending := if line.endsWith "\n" then "" else "\n\\ No newline at end of file\n"
      emit (mark ++ line ++ ending)
  match opts.style with
  | .normal =>
    emit (diffRange beginAt removed ++ kind ++ diffRange beginAt added ++ "\n")
    block left beginAt (beginAt + removed) "< "
    if changed then emit "---\n"
    block right beginAt (beginAt + added) "> "
  | .unified =>
    emit s!"@@ -{unifiedRange start (context + removed)} +{unifiedRange start (context + added)} @@\n"
    block left start beginAt " "
    block left beginAt (beginAt + removed) "-"
    block right beginAt (beginAt + added) "+"
    block left (beginAt + removed) (beginAt + removed + after) " "
  | .context =>
    let side (lines : Array String) (count : Nat) (mark : String) : m Unit := do
      if count > 0 then
        block lines start beginAt "  "
        block lines beginAt (beginAt + count) (if changed then "! " else mark)
        block lines (beginAt + count) (beginAt + count + after) "  "
    emit s!"***************\n*** {diffRange start (context + removed)} ****\n"
    side left removed "- "
    emit s!"--- {diffRange start (context + added)} ----\n"
    side right added "+ "
  | .ed =>
    emit (diffRange beginAt removed ++ kind ++ "\n")
    if added > 0 then
      let mut inText := true
      for line in right.extract beginAt (beginAt + added) do
        if !inText then emit "a\n"
        if line == ".\n" || line == "." then
          -- A single dot would terminate ed input. Insert two and remove one.
          emit "..\n.\ns/.//\n"
          inText := false
        else
          emit (if line.endsWith "\n" then line else line ++ "\n")
          inText := true
      if inText then emit ".\n"
  | .rcs =>
    if removed > 0 then emit s!"d{beginAt + 1} {removed}\n"
    if added > 0 then
      emit s!"a{beginAt + removed} {added}\n"
      for line in right.extract beginAt (beginAt + added) do emit line
  | .side =>
    let layout := SideBySide.layout opts.columns
    let rows (a b nx ny : Nat) (common : Bool) : m Unit := do
      for i in [:max nx ny] do
        let x := if i < nx then left[a + i]? else none
        let y := if i < ny then right[b + i]? else none
        let same := common || x == y
        if same && opts.suppressCommon then continue
        emit (layout.row (x.map Diff.body) (y.map Diff.body) (x.any (·.endsWith "\n"))
          (y.any (·.endsWith "\n")) same opts.leftColumn)
    rows 0 0 beginAt beginAt true
    rows beginAt beginAt removed added region.ignored
    rows (beginAt + removed) (beginAt + added) shared shared true
  | .custom =>
    let group (fmt : Diff.LineFormat) (lines : Array String) (first stop : Nat) : m Unit := do
      unless fmt.isEmpty do
        for i in [first:stop] do
          if let some line := lines[i]? then emit (Diff.formatLine fmt line (i + 1))
    if region.ignored then group opts.formats.common left 0 left.size
    else
      group opts.formats.common left 0 beginAt
      group opts.formats.old left beginAt (beginAt + removed)
      group opts.formats.new right beginAt (beginAt + added)
      group opts.formats.common left (beginAt + removed) left.size

private def diffLines (text : String) : Array String := Id.run do
  let (lines, terminated) := linesOf text
  let n := lines.length
  let mut result := #[]
  for (line, i) in lines.zipIdx do
    result := result.push (if terminated || i + 1 < n then line ++ "\n" else line)
  return result

/-- Collect a small hunk in memory for the output guards. -/
private def renderDiff (a b : String) (opts : Diff.Options := {}) : String :=
  let left := diffLines a
  let right := diffLines b
  let collect (line : String) : StateM String Unit := modify (· ++ line)
  let region := Diff.region opts left right
  if region.ignored && !opts.showCommon then ""
  else ((diffText collect left right region opts).run "").2

#guard Diff.bounds #["a", "a"] #["a", "a", "a"] == (2, 0)
#guard Diff.bounds #["a", "b"] #["a", "x", "b"] == (1, 1)
#guard renderDiff "a\nb\n" "a\nx\nb\n" == "1a2\n> x\n"
#guard renderDiff "old" "" == "1d0\n< old\n\\ No newline at end of file\n"
#guard renderDiff "" "new\n" { style := .unified } == "@@ -0,0 +1 @@\n+new\n"
#guard renderDiff "0\n1\n2\nThree\na\n4\n5\n6\n7\n" "0\n1\n2\nTHREE\nb\n4\n5\n6\n7\n"
  { style := .unified, ignoreCase := true } == "@@ -2,7 +2,7 @@\n 1\n 2\n Three\n-a\n+b\n 4\n 5\n 6\n"
#guard renderDiff "a\nb\n" "a\nx\nb\n" { style := .unified, width := 0 } == "@@ -1,0 +2 @@\n+x\n"
#guard renderDiff "a\n\nb\n" "a\nb\n" { blanks := true } == ""
#guard renderDiff "a\n \nb\n" "a\nb\n" { blanks := true } == "2d1\n<  \n"
#guard renderDiff "a \tb\n" "ab\n" { space := .trailing } == "1c1\n< a \tb\n---\n> ab\n"

#guard renderDiff "a\nb\n" "a\nx\nb\n" { style := .side, columns := 13 } ==
  "a       a\n      > x\nb       b\n"
#guard renderDiff "old\n" "new\nlast" { style := .rcs } == "d1 1\na1 2\nnew\nlast"
#guard renderDiff "" ".\nnext\n" { style := .ed } == "0a\n..\n.\ns/.//\na\nnext\n.\n"
#guard renderDiff "a\n" "a\n" { style := .custom, formats := { common := #[.content] } } == "a"

open System (FilePath)

private def diffFile (a b : String) (opts : Diff.Options) (heading : String) : IO UInt32 := do
  let x ← readOperandBytes a
  let y ← readOperandBytes b
  let identical := x == y
  if identical && !opts.showCommon then return exitOk
  if x.data.contains 0 || y.data.contains 0 then
    if identical then return exitOk
    if opts.brief then IO.println s!"Files {a} and {b} differ"
    else IO.println s!"Binary files {a} and {b} differ"
    return exitFail
  let left := diffLines (decodeLossy x)
  let right := diffLines (decodeLossy y)
  let region := Diff.region opts left right
  if region.ignored && !opts.showCommon then return exitOk
  if opts.brief then
    putStr s!"Files {a} and {b} differ\n"
  else
    if !region.ignored && !heading.isEmpty then IO.println s!"diff {heading} {a} {b}"
    if opts.style == .unified || opts.style == .context then
      -- GNU context headers use the traditional timestamp only in the C locale.
      let traditional ←
        if opts.style == .context && opts.labels.length < 2 then do
          let locale := selectLocale [← IO.getEnv "LC_ALL", ← IO.getEnv "LC_TIME", ← IO.getEnv "LANG"]
          pure (locale == "C" || locale == "POSIX")
        else pure false
      let label := fun (name : String) (i : Nat) => do
        if let some s := opts.labels[i]? then return s
        if name == "-" then return name
        let timestamp := (← (FilePath.mk name).metadata).modified
        let stamp ←
          if traditional then
            IO.ofExcept (formatDate timestamp.sec "" (dateFormat% "%a %b %e %T %Y"))
          else pure (Calendar.fileTime timestamp)
        return name ++ "\t" ++ stamp
      let original ← label a 0
      let revised ← label b 1
      if opts.style == .context then putStr s!"*** {original}\n--- {revised}\n"
      else putStr s!"--- {original}\n+++ {revised}\n"
    diffText putStr left right region opts
    if opts.style == .ed then
      let partialLeft := left.back?.any (fun line => !line.endsWith "\n")
      let partialRight := right.back?.any (fun line => !line.endsWith "\n")
      -- GNU diff terminates each ed diagnostic with an extra newline.
      if partialLeft then reportError "diff" s!"{a}: No newline at end of file\n"
      if partialRight then reportError "diff" s!"{b}: No newline at end of file\n"
      if partialLeft || partialRight then return exitUsage
  return if region.ignored then exitOk else exitFail

private def children (dir : FilePath) (opts : Diff.Options) : IO (List String) := do
  let names := (← dir.readDir).toList.map (·.fileName)
  let included := fun (name : String) => !opts.excluded.any (fun pattern => pattern.matches name.toUTF8)
  return (names.filter included).mergeSort

/-- Merge two sorted directory listings. Report missing entries only at the
first unmatched level and stop cycles through links to ancestor directories. -/
private partial def diffTree (a b : FilePath) (opts : Diff.Options)
    (flags : String) (parents : List (FilePath × FilePath)) : IO UInt32 := do
  let here := (← IO.FS.realPath a, ← IO.FS.realPath b)
  if parents.contains here then throw (IO.userError "recursive directory loop")
  let mut left ← children a opts
  let mut right ← children b opts
  let mut result := exitOk
  while !left.isEmpty || !right.isEmpty do
    let x := left.headD ""
    let y := right.headD ""
    if right.isEmpty || (!left.isEmpty && x < y) then
      IO.println s!"Only in {a}: {x}"
      left := left.tail
      result := max result exitFail
    else if left.isEmpty || y < x then
      IO.println s!"Only in {b}: {y}"
      right := right.tail
      result := max result exitFail
    else
      left := left.tail
      right := right.tail
      let p := a / x
      let q := b / y
      let pType := (← p.metadata).type
      let qType := (← q.metadata).type
      if pType == .dir && qType == .dir then
        result := max result (← diffTree p q opts flags (here :: parents))
      else if pType == .file && qType == .file then
        result := max result (← diffFile p.toString q.toString opts flags)
      else if pType == .dir || qType == .dir then
        let kind := fun (ty : IO.FS.FileType) => if ty == .dir then "directory" else "regular file"
        IO.println s!"File {p} is a {kind pType} while file {q} is a {kind qType}"
        result := max result exitFail
      else throw (IO.userError "cannot compare special files")
  return result

def runDiff : Applet := fun prog args => do
  try
    let (opts, a, b) ← IO.ofExcept (Diff.parse args)
    if opts.recursive && (← (FilePath.mk a).isDir) && (← (FilePath.mk b).isDir) then
      let flags := " ".intercalate ((args.take (args.length - 2)).takeWhile (· != "--"))
      return ← diffTree a b opts flags []
    diffFile a b opts ""
  catch e =>
    reportError prog (describeError e)
    return exitUsage

/-- Standalone entry point for `diff`. -/
abbrev DiffApplet := AppletTag "diff" runDiff

end Lutils
