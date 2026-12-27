-- SPDX-License-Identifier: Apache-2.0
import Lutils.Grep.Regex

namespace Lutils

namespace Csplit

def operands (args : List String) : Except String (String × String) := do
  let [file, pattern] := args | throw "expected FILE PATTERN"
  if file.startsWith "-" && file != "-" then throw "unsupported option"
  return (file, pattern)

/-- Only a regex needs to copy the line bytes. -/
private def selector (data : ByteArray) (pattern : String) :
    Except String (Nat → Nat → Nat → Bool) := do
  if let some n := pattern.toNat? then return fun line _ _ => line == n
  unless pattern.length >= 2 && pattern.startsWith "/" && pattern.endsWith "/" do
    throw "expected line number or /pattern/"
  let regex ← grepCompileRegex false ((pattern.drop 1).dropEnd 1).copy.toUTF8
  return fun _ start stop => regex.matches (data.extract start stop)

/-- A cut points to an existing line, even when the last line has no newline. -/
structure Cut (data : ByteArray) where
  pos : Nat
  valid : pos < data.size
  lineStart : pos = 0 ∨ data[pos - 1]'(by omega) = 10

def findCut (data : ByteArray) (pattern : String) : Except String (Cut data) := do
  let test ← selector data pattern
  if nonempty : 0 < data.size then
    let mut cut : Cut data := ⟨0, nonempty, Or.inl rfl⟩
    let mut line := 1
    for h : i in [:data.size] do
      if lf : data[i]'h.2.1 = 10 then
        if test line cut.pos i then return cut
        if next : i + 1 < data.size then
          cut := ⟨i + 1, next, Or.inr lf⟩
          line := line + 1
        else throw "split point not found"
    if test line cut.pos data.size then return cut
  throw "split point not found"

def Cut.first {data : ByteArray} (cut : Cut data) : ByteArray := data.extract 0 cut.pos

def Cut.second {data : ByteArray} (cut : Cut data) : ByteArray := data.extract cut.pos data.size

theorem Cut.partition {data : ByteArray} (cut : Cut data) :
    cut.first ++ cut.second = data := by
  unfold Cut.first Cut.second
  rw [← ByteArray.extract_eq_extract_append_extract _ (Nat.zero_le cut.pos) (Nat.le_of_lt cut.valid)]
  simp

/-- Both reported counts are exact and the selected line makes the second file nonempty. -/
theorem Cut.sizes {data : ByteArray} (cut : Cut data) :
    cut.first.size = cut.pos ∧ cut.second.size = data.size - cut.pos ∧
      0 < cut.second.size := by
  have := cut.valid
  simp only [Cut.first, Cut.second, ByteArray.size_extract]
  omega

#guard (operands ["-", "2"]).toOption == some ("-", "2")
#guard (operands ["--", "2"]).toOption.isNone
#guard ((findCut (ByteArray.mk #[255, 0, 10, 10, 97]) "3").toOption.map Cut.pos) == some 4
#guard ((findCut "é\n\ntail".toUTF8 "/^$/").toOption.map Cut.pos) == some 3
#guard ((findCut "one\ntwo".toUTF8 "/two$/").toOption.map Cut.pos) == some 4
#guard (findCut "one\n".toUTF8 "2").toOption.isNone
#guard (findCut ByteArray.empty "1").toOption.isNone
#guard match findCut ByteArray.empty "/[/" with
  | .error msg => msg == "Unmatched ["
  | .ok _ => false

end Csplit

/-- Split before the first selected line, preserving the original bytes. -/
def runCsplit : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "csplit FILE LINE|/PATTERN/" args then return code
  try
    let (file, pattern) ← IO.ofExcept (Csplit.operands args)
    let data ← readOperandBytes file
    let cut ← IO.ofExcept (Csplit.findCut data pattern)
    let first ← IO.FS.Handle.mk "xx00" .writeNew
    let second ← IO.FS.Handle.mk "xx01" .writeNew
    first.write cut.first
    first.flush
    second.write cut.second
    second.flush
    IO.println cut.pos
    IO.println (data.size - cut.pos)
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `csplit`. -/
abbrev CsplitApplet := AppletTag "csplit" runCsplit

end Lutils
