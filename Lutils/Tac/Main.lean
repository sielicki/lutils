-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common
import Lutils.Shared.Regex

namespace Lutils
namespace Tac

/-- Match at a byte offset, returning the end of a separator that fits in the
remaining prefix. Search order and separator attachment are independent. -/
abbrev Separator := ByteArray → Nat → Nat → Option Nat

private def literal (bytes : ByteArray) : Separator :=
  if bytes.size == 1 then
    let byte := bytes[0]?
    fun input i limit => if i < limit && input[i]? == byte then some (i + 1) else none
  else fun input start limit => Id.run do
    if start + bytes.size > limit then return none
    for h : i in [:bytes.size] do
      if input[start + i]? != some (bytes[i]'h.upper) then return none
    return some (start + bytes.size)

def separator (text : String) (regex : Bool) : Except String Separator := do
  if !regex then return literal (if text.isEmpty then ByteArray.mk #[0] else text.toUTF8)
  if text.isEmpty then throw "separator cannot be empty"
  let re ← PosixRegex.compile text false false (emacs := true)
  return re.matchEnd?

@[inline] private def appendRecord (input out : ByteArray) (start stop : Nat) : ByteArray :=
  input.copySlice start out out.size (stop - start) false

private theorem appendRecord_spec (input out : ByteArray) (start stop : Nat) :
    appendRecord input out start stop = out ++ input.extract start stop := by
  apply ByteArray.ext
  rw [ByteArray.data_append, ByteArray.extract]
  have tail (n : Nat) : out.data.extract (out.data.size + n) out.data.size = #[] :=
    Array.extract_eq_empty_of_le (by simp)
  simp [appendRecord, ByteArray.copySlice, ← ByteArray.size_data, tail]

/-- Scan candidate starts from the right. The last match starts at `limit`,
but its bytes can still belong to the pending record ending at `stop`.
Decrementing the start also guarantees progress on a zero-width match. -/
private def reverseInto (input : ByteArray) (sep : Separator) (before : Bool) :
    Nat → Nat → Nat → ByteArray → ByteArray
  | 0, _, stop, out => appendRecord input out 0 stop
  | i + 1, limit, stop, out =>
    match sep input i limit with
    | none => reverseInto input sep before i limit stop out
    | some finish =>
      let cut := if before then i else min stop (max i finish)
      reverseInto input sep before i i cut (appendRecord input out cut stop)

def reverseRecords (sep : Separator) (before : Bool) (input : ByteArray) : ByteArray :=
  reverseInto input sep before input.size input.size input.size (ByteArray.emptyWithCapacity input.size)

private theorem reverseInto_perm (input : ByteArray) (sep : Separator) (before : Bool)
    (n limit stop : Nat) (out : ByteArray) (h : n ≤ stop) :
    (reverseInto input sep before n limit stop out).data.toList.Perm
      (out ++ input.extract 0 stop).data.toList := by
  induction n generalizing limit stop out with
  | zero => simp [reverseInto, appendRecord_spec]
  | succ i ih =>
    rw [reverseInto]
    split
    · exact ih limit stop out (Nat.le_of_succ_le h)
    next finish _ =>
      let cut := if before then i else min stop (max i finish)
      have bounds : i ≤ cut ∧ cut ≤ stop := by unfold cut; split <;> omega
      refine (ih i cut _ bounds.1).trans ?_
      rw [appendRecord_spec, ByteArray.append_assoc,
        ByteArray.extract_eq_extract_append_extract cut (Nat.zero_le _) bounds.2]
      simp only [ByteArray.toList_data_append]
      exact List.Perm.append_left _ List.perm_append_comm

/-- Neither separator placement nor the choice of matcher can lose or duplicate bytes. -/
theorem reverseRecords_perm (sep : Separator) (before : Bool) (input : ByteArray) :
    (reverseRecords sep before input).data.toList.Perm input.data.toList := by
  have h := reverseInto_perm input sep before input.size input.size input.size
    ByteArray.empty (Nat.le_refl _)
  rw [ByteArray.extract_zero_size, ByteArray.empty_append] at h
  exact h

inductive Request where
  | help
  | version
  | files (sep : Separator) (before : Bool) (names : List String)

private def optionError (message : String) : String :=
  s!"{message}\nTry 'tac --help' for more information."

/-- A separate separator consumes the next argument verbatim, including --.
In a short option cluster, everything following s belongs to its value. -/
def parse (args : List String) : Except String Request := do
  let mut before := false
  let mut regex := false
  let mut text := "\n"
  let mut missing : Option String := none
  let mut positional := false
  let mut files := #[]
  for arg in args do
    if missing.isSome then
      text := arg
      missing := none
    else if positional || arg == "-" || !arg.startsWith "-" then files := files.push arg
    else if arg == "--" then positional := true
    else if arg == "--help" then return .help
    else if arg == "--version" then return .version
    else if arg == "--before" then before := true
    else if arg == "--regex" then regex := true
    else if arg == "--separator" then missing := some "option '--separator' requires an argument"
    else if arg.startsWith "--separator=" then text := (arg.drop "--separator=".length).copy
    else if arg.startsWith "--" then throw (optionError s!"unrecognized option '{arg}'")
    else
      let (flags, rest) := (arg.drop 1).copy.toList.span (· != 's')
      for flag in flags do
        match flag with
        | 'b' => before := true
        | 'r' => regex := true
        | _ => throw (optionError s!"invalid option -- '{flag}'")
      if let _ :: value := rest then
        if value.isEmpty then missing := some "option requires an argument -- 's'"
        else text := String.ofList value
  if let some message := missing then throw (optionError message)
  return .files (← separator text regex) before (operandsOrStdin files.toList)

#guard match parse [] with
  | .ok (.files _ false ["-"]) => true
  | _ => false
#guard match parse ["-", "a", "--", "-b"] with
  | .ok (.files _ false ["-", "a", "-b"]) => true
  | _ => false
#guard match parse ["a", "-b", "-c"] with
  | .error message => message == optionError "invalid option -- 'c'"
  | .ok _ => false
#guard match parse ["-bs,"] with
  | .ok (.files sep before _) => reverseRecords sep before "a,b:c,".toUTF8 == ",,b:ca".toUTF8
  | _ => false
#guard match parse ["-r", "-s", "[,:]"] with
  | .ok (.files sep before _) => reverseRecords sep before "a,b:c,".toUTF8 == "c,b:a,".toUTF8
  | _ => false
#guard reverseRecords (literal "aa".toUTF8) false "xaaay".toUTF8 == "yxaaa".toUTF8

end Tac

/-- Reverse newline-terminated records without decoding their bytes. -/
def reverseNewlineRecords (input : ByteArray) : ByteArray :=
  Tac.reverseRecords (Tac.literal "\n".toUTF8) false input

theorem reverseNewlineRecords_perm (input : ByteArray) :
    (reverseNewlineRecords input).data.toList.Perm input.data.toList :=
  Tac.reverseRecords_perm (Tac.literal "\n".toUTF8) false input

#guard reverseNewlineRecords ByteArray.empty == ByteArray.empty
#guard reverseNewlineRecords "a\n\nb".toUTF8 == "b\na\n".toUTF8
#guard reverseNewlineRecords (ByteArray.mk #[255, 10, 0, 128, 10]) ==
  ByteArray.mk #[0, 128, 10, 255, 10]

/-- Print each file with its records reversed. -/
def runTac : Applet := fun prog args => do
  let (sep, before, files) ← match Tac.parse args with
    | .ok .help => return ← helpAndExit prog "tac [-br] [-s STRING] [FILE]..."
    | .ok .version => return ← versionAndExit prog
    | .ok (.files sep before files) => pure (sep, before, files)
    | .error message =>
      reportError prog message
      return exitFail
  let mut status := exitOk
  for file in files do
    try
      writeStdout (Tac.reverseRecords sep before (← readOperandBytes file))
    catch e =>
      if isBrokenPipe e then return exitOk
      reportFileError prog file e
      status := exitFail
  return status

abbrev TacApplet := AppletTag "tac" runTac

end Lutils
