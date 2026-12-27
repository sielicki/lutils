-- SPDX-License-Identifier: Apache-2.0
/- Rev utility implementation. -/
import Lutils.Shared.ByteFold
import Lutils.Shared.Common

namespace Lutils

/-- Reverse Unicode characters without materializing a character list. -/
def reverseChars (s : String) : String :=
  s.foldr (fun c acc => acc.push c) ""

private theorem foldrPush_eq_ofListReverse (xs : List Char) :
    xs.foldr (fun c acc => acc.push c) "" = String.ofList xs.reverse := by
  induction xs with
  | nil => simp
  | cons c cs ih =>
      simp only [List.foldr_cons, List.reverse_cons]
      rw [ih, String.ofList_append, ← String.singleton_eq_ofList,
          String.append_singleton]

/-- The direct scan agrees with the earlier list-based character reversal. -/
theorem reverseChars_eq_ofListReverse (s : String) :
    reverseChars s = String.ofList s.toList.reverse := by
  simp only [reverseChars, String.foldr_eq_foldr_toList,
             foldrPush_eq_ofListReverse]

/-- Reversing the characters twice restores the line. -/
theorem reverseChars_involutive (s : String) :
    reverseChars (reverseChars s) = s := by
  simp [reverseChars_eq_ofListReverse]

namespace Rev

private def options (args : List String) : Except String (UInt8 × List String) := do
  let (before, positional) := splitDoubleDash args
  let mut sep : UInt8 := 10
  let mut filesRev : List String := []
  for a in before do
    if a == "--zero" || (a.startsWith "-0" && (a.toList.drop 2).all (· == '0')) then
      sep := 0
    else if a.startsWith "-" && a != "-" then
      throw s!"invalid option -- '{a}'"
    else
      filesRev := a :: filesRev
  return (sep, operandsOrStdin (filesRev.reverse ++ positional))

#guard (options ["--zero"]).toOption == some (0, ["-"])
#guard (options ["file", "-0", "--", "--zero"]).toOption == some (0, ["file", "--zero"])
#guard (options ["--", "-0"]).toOption == some (10, ["-0"])
#guard (options ["-0x"]).toOption.isNone

private def reverseRecord (bytes : ByteArray) : ByteArray :=
  (reverseChars (decodeLossy bytes)).toUTF8

@[inline] private def emit (sep : UInt8) (acc : ByteArray × ByteArray) (b : UInt8) :
    ByteArray × ByteArray :=
  if b = sep then (ByteArray.empty, (acc.2 ++ reverseRecord acc.1).push sep)
  else (acc.1.push b, acc.2)

/-- Keep an incomplete record as bytes so a read may split a UTF-8 character. -/
def step (sep : UInt8) (pending input : ByteArray) : ByteArray × ByteArray :=
  foldBytes (emit sep) (pending, ByteArray.empty) input

/-- Splitting a read preserves both the pending record and the output. -/
theorem step_append (sep : UInt8) (pending a b : ByteArray) :
    step sep pending (a ++ b) =
      let first := step sep pending a
      let second := step sep first.1 b
      (second.1, first.2 ++ second.2) := by
  unfold step
  rw [foldBytes_append]
  generalize foldBytes (emit sep) (pending, ByteArray.empty) a = first
  let prepend := fun acc : ByteArray × ByteArray => (acc.1, first.2 ++ acc.2)
  have commute (acc : ByteArray × ByteArray) (x : UInt8) :
      emit sep (prepend acc) x = prepend (emit sep acc x) := by
    by_cases h : x = sep
    · simp only [emit, prepend, ite_eq_left h, ← ByteArray.append_toByteArray_singleton,
        ByteArray.append_assoc]
    · simp only [emit, prepend, ite_eq_right h]
  simp only [foldBytes_eq_foldl]
  simpa only [prepend, ByteArray.append_empty] using
    List.foldl_hom prepend (g₁ := emit sep) (g₂ := emit sep)
      (l := b.data.toList) (init := (first.1, ByteArray.empty)) commute

private def transducer (sep : UInt8) : ByteStreamTransducer ByteArray Unit :=
  { initial := ByteArray.empty
    step := step sep
    finish := fun pending => (reverseRecord pending, ()) }

#guard step 0 "ab\n".toUTF8 "c\x00\x00tail".toUTF8 == ("tail".toUTF8, "c\nba\x00\x00".toUTF8)
#guard ((transducer 0).finish "é中\n".toUTF8).1 == "\n中é".toUTF8

end Rev

/-- Reverse characters in newline- or NUL-delimited records, one file at a time. -/
def runRev : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "rev [-0|--zero] [FILE]..." args then return code
  let (sep, files) ← match Rev.options args with
    | .ok opts => pure opts
    | .error message =>
      reportError prog message
      return exitFail
  let mut status := exitOk
  for file in files do
    try
      runByteStream file .eightKiB (Rev.transducer sep)
    catch e =>
      if isBrokenPipe e then return exitOk
      reportFileError prog file e
      status := exitFail
  return status

/-- Standalone entry point for `rev`. -/
abbrev RevApplet := AppletTag "rev" runRev

end Lutils
