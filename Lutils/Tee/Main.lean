-- SPDX-License-Identifier: Apache-2.0
/- Tee utility implementation. -/
import Batteries.Data.Except
import Lutils.Shared.Common

namespace Lutils

/-- Choose append mode and keep destinations in command-line order. -/
def teeOptions (args : List String) : Except String (Bool × List String) :=
  go false [] args
where
  go (append : Bool) (filesRev : List String) : List String → Except String (Bool × List String)
    | [] => .ok (append, filesRev.reverse)
    | arg :: rest =>
      if arg = "--" then .ok (append, filesRev.reverse ++ rest)
      else if arg == "-a" || arg == "--append" then go true filesRev rest
      else if arg == "-i" || arg == "--ignore-interrupts" then go append filesRev rest
      else if arg.startsWith "-" && arg.length > 1 then .error s!"invalid option -- '{arg}'"
      else go append (arg :: filesRev) rest

/-- The first terminator adds literal destinations without changing the mode or an earlier error. -/
theorem teeOptions_terminator (before after : List String) (h : "--" ∉ before) :
    teeOptions (before ++ "--" :: after) =
      (teeOptions before).map (fun (append, files) => (append, files ++ after)) := by
  unfold teeOptions
  generalize false = append, ([] : List String) = filesRev
  induction before generalizing append filesRev with
  | nil => rfl
  | cons arg rest ih =>
    simp only [List.mem_cons, not_or] at h
    simp only [List.cons_append, teeOptions.go, ite_eq_right (Ne.symm h.1)]
    split
    · apply ih; exact h.2
    split
    · apply ih; exact h.2
    split
    · rfl
    apply ih; exact h.2

#guard teeOptions ["out", "-i", "-a", "-", "out"] = .ok (true, ["out", "-", "out"])
#guard teeOptions ["--ignore-interrupts", "--append", "log"] = .ok (true, ["log"])
#guard teeOptions ["log", "--", "-a", "--"] = .ok (false, ["log", "-a", "--"])
#guard teeOptions ["log", "-x", "-y"] = .error "invalid option -- '-x'"

/-- `tee [-a] [FILE]...`: copy stdin to stdout and each file. -/
def runTee : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "tee [OPTION]... [FILE]..." args then
    return code
  let (append, files) ← match teeOptions args with
    | .ok opts => pure opts
    | .error message =>
      reportError prog message
      return exitFail
  let stdin ← IO.getStdin
  let stdout ← IO.getStdout
  let mut outputs := #[("'standard output'", stdout)]
  let mut status := exitOk
  for file in files do
    try
      let h ← IO.FS.Handle.mk file (if append then .append else .write)
      outputs := outputs.push (file, IO.FS.Stream.ofHandle h)
    catch e =>
      reportFileError prog file e
      status := exitFail
  while !outputs.isEmpty do
    let chunk ← stdin.read 8192
    if chunk.isEmpty then break
    let mut i := 0
    while h : i < outputs.size do
      let (name, stream) := outputs[i]
      try
        stream.write chunk
        -- A buffered write may only fail when the stream is flushed.
        stream.flush
        i := i + 1
      catch e =>
        if isBrokenPipe e then return status
        match e with
        | .resourceExhausted _ _ details => reportError prog s!"{name}: {details.capitalize}"
        | _ => reportFileError prog name e
        status := exitFail
        -- The next output moves into this slot and still needs this chunk.
        outputs := outputs.eraseIdx i h
  return status

/-- Standalone entry point for `tee`. -/
abbrev TeeApplet := AppletTag "tee" runTee

end Lutils
