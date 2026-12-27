-- SPDX-License-Identifier: Apache-2.0
/- Tac utility implementation. -/
import Lutils.Shared.Common

namespace Lutils

@[inline] private def appendRecord (input out : ByteArray) (start stop : Nat) : ByteArray :=
  input.copySlice start out out.size (stop - start) false

private theorem appendRecord_spec (input out : ByteArray) (start stop : Nat) :
    appendRecord input out start stop = out ++ input.extract start stop := by
  apply ByteArray.ext
  rw [ByteArray.data_append, ByteArray.extract]
  have tail (n : Nat) : out.data.extract (out.data.size + n) out.data.size = #[] :=
    Array.extract_eq_empty_of_le (by simp)
  simp [appendRecord, ByteArray.copySlice, ← ByteArray.size_data, tail]

/-- Scan backwards through the first `n` bytes. The prefix ending at `stop`
still needs to be emitted. -/
private def reverseInto (input : ByteArray) :
    (n : Nat) → n ≤ input.size → Nat → ByteArray → ByteArray
  | 0, _, stop, out => appendRecord input out 0 stop
  | i + 1, bound, stop, out =>
    if input[i]'bound == 10 then
      reverseInto input i (Nat.le_of_succ_le bound) (i + 1) (appendRecord input out (i + 1) stop)
    else
      reverseInto input i (Nat.le_of_succ_le bound) stop out

/-- Reverse records without decoding their bytes. A newline belongs to the
record on its left, so a trailing newline never starts another record. -/
def reverseNewlineRecords (input : ByteArray) : ByteArray :=
  reverseInto input (input.size - 1) (Nat.sub_le _ _) input.size
    (ByteArray.emptyWithCapacity input.size)

private theorem reverseInto_perm (input : ByteArray) (n : Nat) (bound : n ≤ input.size)
    (stop : Nat) (out : ByteArray) (h : n ≤ stop) :
    (reverseInto input n bound stop out).data.toList.Perm
      (out ++ input.extract 0 stop).data.toList := by
  induction n generalizing stop out with
  | zero => simp [reverseInto, appendRecord_spec]
  | succ i ih =>
    rw [reverseInto]
    split
    · refine (ih (Nat.le_of_succ_le bound) (i + 1) _ (Nat.le_succ i)).trans ?_
      rw [appendRecord_spec, ByteArray.append_assoc,
        ByteArray.extract_eq_extract_append_extract (i + 1) (Nat.zero_le _) h]
      simp only [ByteArray.toList_data_append]
      exact List.Perm.append_left _ List.perm_append_comm
    · exact ih (Nat.le_of_succ_le bound) stop out (Nat.le_of_succ_le h)

/-- Reordering records preserves the count of every byte, including newlines. -/
theorem reverseNewlineRecords_perm (input : ByteArray) :
    (reverseNewlineRecords input).data.toList.Perm input.data.toList := by
  have h := reverseInto_perm input (input.size - 1) (Nat.sub_le _ _) input.size
    ByteArray.empty (Nat.sub_le _ _)
  rw [ByteArray.extract_zero_size, ByteArray.empty_append] at h
  exact h

#guard reverseNewlineRecords ByteArray.empty == ByteArray.empty
#guard reverseNewlineRecords "a\n\nb".toUTF8 == "b\na\n".toUTF8
#guard reverseNewlineRecords (ByteArray.mk #[255, 10, 0, 128, 10]) ==
  ByteArray.mk #[0, 128, 10, 255, 10]

private def tacFiles (args : List String) : Except String (List String) :=
  let (before, positional) := splitDoubleDash args
  match before.find? (fun a => a.startsWith "-" && a.length > 1) with
  | some arg => .error s!"invalid option -- '{arg}'"
  | none => .ok (operandsOrStdin (before ++ positional))

#guard (tacFiles []).toOption == some ["-"]
#guard (tacFiles ["-", "a", "--", "-b"]).toOption == some ["-", "a", "-b"]
#guard match tacFiles ["a", "-b", "-c"] with
  | .error message => message == "invalid option -- '-b'"
  | .ok _ => false

/-- `tac [FILE]...`: print each file with its lines reversed. -/
def runTac : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "tac [FILE]..." args then return code
  let files ← match tacFiles args with
    | .ok files => pure files
    | .error message =>
      reportError prog message
      return exitFail
  let mut status := exitOk
  for file in files do
    try
      writeStdout (reverseNewlineRecords (← readOperandBytes file))
    catch e =>
      if isBrokenPipe e then return exitOk
      reportFileError prog file e
      status := exitFail
  return status

/-- Standalone entry point for `tac`. -/
abbrev TacApplet := AppletTag "tac" runTac

end Lutils
