-- SPDX-License-Identifier: Apache-2.0
import Lutils.Csplit.Options
import Lutils.Grep.Regex

namespace Lutils

namespace Csplit

/-- Only a regex needs to copy the line bytes. -/
private def selector (data : ByteArray) (pattern : String) :
    Except String (Nat → Nat → Nat → Bool) := do
  if let some n := pattern.toNat? then return fun line _ _ => line == n
  unless pattern.length >= 2 && pattern.startsWith "/" && pattern.endsWith "/" do
    throw "expected line number or /pattern/"
  let regex ← grepCompileRegex false ((pattern.drop 1).dropEnd 1).copy.toUTF8
  return fun _ start stop => regex.matches (data.extract start stop)

/-- A cut points to an existing line, even when the last line has no newline. -/
structure LineStart (data : ByteArray) where
  pos : Nat
  valid : pos < data.size
  lineStart : pos = 0 ∨ data[pos - 1]'(by omega) = 10

structure Cut (data : ByteArray) extends LineStart data where
  after : Nat
  bounds : pos < after ∧ after ≤ data.size

/-- Record the end of the selected line while scanning, including its LF if present. -/
private def scan (data : ByteArray) (test : Nat → Nat → Nat → Bool)
    (line : Nat) (start : LineStart data) (i : Nat) (lo : start.pos ≤ i) : Except String (Cut data) :=
  if h : i < data.size then
    if lf : data[i] = 10 then
      if test line start.pos i then .ok ⟨start, i + 1, by omega⟩
      else if next : i + 1 < data.size then
        scan data test (line + 1) ⟨i + 1, next, Or.inr lf⟩ (i + 1) (Nat.le_refl _)
      else .error "split point not found"
    else scan data test line start (i + 1) (by omega)
  else if test line start.pos data.size then
    .ok ⟨start, data.size, start.valid, Nat.le_refl _⟩
  else .error "split point not found"
termination_by data.size - i
decreasing_by all_goals omega

def findCut (data : ByteArray) (pattern : String) : Except String (Cut data) := do
  let test ← selector data pattern
  if nonempty : 0 < data.size then
    scan data test 1 ⟨0, nonempty, Or.inl rfl⟩ 0 (Nat.le_refl _)
  else throw "split point not found"

def Cut.first {data : ByteArray} (cut : Cut data) : ByteArray := data.extract 0 cut.pos

def Cut.second {data : ByteArray} (cut : Cut data) : ByteArray := data.extract cut.pos data.size

def Cut.remainder {data : ByteArray} (cut : Cut data) : ByteArray := data.extract cut.after data.size

theorem Cut.partition {data : ByteArray} (cut : Cut data) :
    cut.first ++ cut.second = data := by
  unfold Cut.first Cut.second
  rw [← ByteArray.extract_eq_extract_append_extract _ (Nat.zero_le cut.pos) (Nat.le_of_lt cut.valid)]
  simp

/-- Reinserting just the suppressed record between the two pieces restores the input. -/
theorem Cut.suppressed_partition {data : ByteArray} (cut : Cut data) :
    cut.first ++ data.extract cut.pos cut.after ++ cut.remainder = data := by
  unfold Cut.remainder
  rw [ByteArray.append_assoc,
    ← ByteArray.extract_eq_extract_append_extract _ (Nat.le_of_lt cut.bounds.1) cut.bounds.2]
  exact cut.partition

/-- Both reported counts are exact and the selected line makes the second file nonempty. -/
theorem Cut.sizes {data : ByteArray} (cut : Cut data) :
    cut.first.size = cut.pos ∧ cut.second.size = data.size - cut.pos ∧
      0 < cut.second.size := by
  have := cut.valid
  simp only [Cut.first, Cut.second, ByteArray.size_extract]
  omega

/-- Elide empty pieces before assigning consecutive output numbers. -/
def Cut.pieces {data : ByteArray} (cut : Cut data) (suppress elide : Bool) : List ByteArray :=
  let chunks := [cut.first, if suppress then cut.remainder else cut.second]
  if elide then chunks.filter (fun b => !b.isEmpty) else chunks

#guard (options ["-", "2"]).toOption.any fun cfg => cfg.file == "-" && cfg.pattern == "2"
#guard ((findCut (ByteArray.mk #[255, 0, 10, 10, 97]) "3").toOption.map (·.pos)) == some 4
#guard ((findCut "é\n\ntail".toUTF8 "/^$/").toOption.map (·.pos)) == some 3
#guard ((findCut "one\ntwo".toUTF8 "/two$/").toOption.map (·.pos)) == some 4
#guard (findCut "one\ntwo".toUTF8 "2").toOption.any fun cut =>
  cut.pieces true false == ["one\n".toUTF8, ByteArray.empty]
#guard (findCut "\nrest".toUTF8 "/^$/").toOption.any fun cut =>
  cut.pieces true true == ["rest".toUTF8]
#guard (findCut "only".toUTF8 "1").toOption.any fun cut => (cut.pieces true true).isEmpty
#guard (findCut "one\n".toUTF8 "2").toOption.isNone
#guard (findCut ByteArray.empty "1").toOption.isNone
#guard match findCut ByteArray.empty "/[/" with
  | .error msg => msg == "Unmatched ["
  | .ok _ => false

end Csplit

/-- Split before the first selected line, preserving the original bytes. -/
def runCsplit : Applet := fun prog args => do
  let usage := "csplit [-sqz] [-f PREFIX] [-n DIGITS] [-b FORMAT] [--suppress-matched] FILE LINE|/PATTERN/"
  if let some code ← handleMetaFlags prog usage args then return code
  try
    let opts ← IO.ofExcept (Csplit.options args)
    let data ← readOperandBytes opts.file
    let cut ← IO.ofExcept (Csplit.findCut data opts.pattern)
    let pieces := cut.pieces opts.suppress opts.elide
    let outputs ← pieces.zipIdx.mapM fun (_, index) =>
      IO.FS.Handle.mk (opts.stem ++ opts.suffix.render index) .writeNew
    for handle in outputs, bytes in pieces do
      handle.write bytes
      handle.flush
      unless opts.quiet do IO.println bytes.size
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `csplit`. -/
abbrev CsplitApplet := AppletTag "csplit" runCsplit

end Lutils
