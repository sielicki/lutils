-- SPDX-License-Identifier: Apache-2.0
/- Tee utility implementation. -/
import Batteries.Data.Except
import Lutils.Shared.Common
import Lutils.Shared.PathQuote

namespace Lutils
namespace Tee

inductive Mode where
  | standard | warn | warnNopipe | exit | exitNopipe
  deriving DecidableEq

structure Options where
  append : Bool := false
  ignoreInterrupts : Bool := false
  mode : Mode := .standard
  deriving DecidableEq

inductive ParseError where
  | option (message : String)
  | mode (value : String) (ambiguous : Bool)
  deriving DecidableEq

private def modes : List (String × Mode) :=
  [("warn", .warn), ("warn-nopipe", .warnNopipe), ("exit", .exit), ("exit-nopipe", .exitNopipe)]

private def parseMode (value : String) : Except ParseError Mode :=
  match modes.lookup value, modes.filter (fun entry => entry.1.startsWith value) with
  | some mode, _ | none, [(_, mode)] => .ok mode
  | none, candidates => .error (.mode value (!candidates.isEmpty))

private def ParseError.message (err : ParseError) (unicode : Bool) : String :=
  match err with
  | .option msg => msg
  | .mode value ambiguous =>
    let reason := if ambiguous then "ambiguous" else "invalid"
    let quoted := fun s : String => if unicode then s!"‘{s}’" else s!"'{s}'"
    let choices := modes.map fun entry => "  - " ++ quoted entry.1
    s!"{reason} argument {quoted value} for {quoted "--output-error"}\nValid arguments are:\n" ++
      "\n".intercalate choices

private def Options.flag (opts : Options) (arg : String) : Except ParseError Options := do
  if arg.startsWith "--" then
    let name := (arg.splitOn "=").headD arg
    if name.length > 2 && "--output-error".startsWith name then
      let mode ← if arg == name then pure Mode.warnNopipe else parseMode (arg.drop (name.length + 1)).copy
      return { opts with mode }
    if name.length > 2 then
      if let some flag := ["--append", "--ignore-interrupts"].find? (·.startsWith name) then
        if arg != name then throw (.option s!"option '{flag}' doesn't allow an argument")
        if flag == "--append" then return { opts with append := true }
        return { opts with ignoreInterrupts := true }
    throw (.option s!"unrecognized option '{arg}'")
  let mut result := opts
  for c in arg.toList.tail do
    match c with
    | 'a' => result := { result with append := true }
    | 'i' => result := { result with ignoreInterrupts := true }
    | 'p' => result := { result with mode := .warnNopipe }
    | _ => throw (.option s!"invalid option -- '{c}'")
  return result

inductive Action where
  | stop | discardOutput | warn | fail
  deriving DecidableEq

/-- An ignored pipe is retired without affecting other outputs or the exit status. -/
def Mode.onError (mode : Mode) (brokenPipe : Bool) : Action :=
  match mode, brokenPipe with
  | .standard, true => .stop
  | .warnNopipe, true | .exitNopipe, true => .discardOutput
  | .exit, _ | .exitNopipe, _ => .fail
  | _, _ => .warn

theorem discardOutput_iff (mode : Mode) (pipe : Bool) :
    mode.onError pipe = .discardOutput ↔ pipe = true ∧ (mode = .warnNopipe ∨ mode = .exitNopipe) := by
  cases mode <;> cases pipe <;> decide

end Tee

/-- Parse flags in order, keeping literal destinations after the first terminator. -/
def teeOptions (args : List String) : Except Tee.ParseError (Tee.Options × List String) :=
  go {} [] args
where
  go (opts : Tee.Options) (filesRev : List String) :
      List String → Except Tee.ParseError (Tee.Options × List String)
    | [] => .ok (opts, filesRev.reverse)
    | arg :: rest =>
      if arg = "--" then .ok (opts, filesRev.reverse ++ rest)
      else if arg.startsWith "-" && arg.length > 1 then
        match opts.flag arg with
        | .ok next => go next filesRev rest
        | .error e => .error e
      else go opts (arg :: filesRev) rest

/-- The first terminator adds literal destinations without changing the mode or an earlier error. -/
theorem teeOptions_terminator (before after : List String) (h : "--" ∉ before) :
    teeOptions (before ++ "--" :: after) =
      (teeOptions before).map (fun (opts, files) => (opts, files ++ after)) := by
  unfold teeOptions
  generalize ({} : Tee.Options) = opts, ([] : List String) = filesRev
  induction before generalizing opts filesRev with
  | nil => rfl
  | cons arg rest ih =>
    simp only [List.mem_cons, not_or] at h
    simp only [List.cons_append, teeOptions.go, ite_eq_right (Ne.symm h.1)]
    split
    · cases opts.flag arg with
      | ok => apply ih; exact h.2
      | error => rfl
    apply ih; exact h.2

#guard teeOptions ["out", "-i", "-a", "-", "out"] =
  .ok ({ append := true, ignoreInterrupts := true }, ["out", "-", "out"])
#guard teeOptions ["--ignore-interrupts", "--append", "log"] =
  .ok ({ append := true, ignoreInterrupts := true }, ["log"])
#guard teeOptions ["log", "--", "-a", "--"] = .ok ({}, ["log", "-a", "--"])
#guard teeOptions ["log", "-x", "-y"] = .error (.option "invalid option -- 'x'")
#guard teeOptions ["-ap", "a", "--output-error=exit"] =
  .ok ({ append := true, mode := .exit }, ["a"])
#guard teeOptions ["--output-error=exit", "-p"] = .ok ({ mode := .warnNopipe }, [])
#guard teeOptions ["--output-error", "exit"] = .ok ({ mode := .warnNopipe }, ["exit"])
#guard teeOptions ["--output-error=warn-n"] = .ok ({ mode := .warnNopipe }, [])
#guard teeOptions ["--output-error=e"] = .error (.mode "e" true)
#guard teeOptions ["--output-error=bad"] = .error (.mode "bad" false)

private def teeError (prog name : String) (e : IO.Error) : IO Unit := do
  let path ← if name.isEmpty || name.toList.any (fun c => " \t\n'\"$&;|()<>*?[]".contains c) then
      pure (shellQuotePath name (← unicodeLocale))
    else pure name
  let reason := match e with
    | .inappropriateType _ Errno.eisdir _ => "Is a directory"
    | .inappropriateType _ Errno.enotdir _ => "Not a directory"
    | .resourceExhausted _ _ details => details.capitalize
    | .resourceVanished Errno.epipe _ => "Broken pipe"
    | _ => describeError e
  reportError prog s!"{path}: {reason}"

private def teeFiles (prog : String) (opts : Tee.Options) (files : List String) : IO UInt32 := do
  let stdin ← IO.getStdin
  let stdout ← IO.getStdout
  let mut outputs := #[("standard output", stdout)]
  let mut status := exitOk
  for file in files do
    try
      let h ← IO.FS.Handle.mk file (if opts.append then .append else .write)
      outputs := outputs.push (file, IO.FS.Stream.ofHandle h)
    catch e =>
      teeError prog file e
      if opts.mode.onError false = .fail then return exitFail
      status := exitFail
  while !outputs.isEmpty do
    let chunk ← match ← (stdin.read ByteChunkSize.eightKiB.value).toBaseIO with
      | .ok data => pure data
      | .error (.interrupted ..) => continue
      | .error e =>
        reportError prog s!"read error: {describeError e}"
        return exitFail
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
        match opts.mode.onError (isBrokenPipe e) with
        | .stop => return status
        | .discardOutput => pure ()
        | .warn =>
          teeError prog name e
          status := exitFail
        | .fail =>
          teeError prog name e
          return exitFail
        -- The next output moves into this slot and still needs this chunk.
        outputs := outputs.eraseIdx i h
  return status

-- Discard SIGINT in the kernel for the lifetime of this standalone process.
-- A repeating asynchronous waiter can still have callbacks pending at exit.
@[extern "lu_tee_ignore_interrupts"] private opaque ignoreInterrupts : IO Unit

/-- Copy stdin to stdout and each file, stopping when no destinations remain. -/
def runTee : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog
      "tee [-aip] [--output-error[=warn|warn-nopipe|exit|exit-nopipe]] [FILE]..." args then
    return code
  match teeOptions args with
  | .error err =>
    reportError prog (err.message (← unicodeLocale))
    IO.eprintln s!"Try '{prog} --help' for more information."
    return exitFail
  | .ok (opts, files) =>
    if opts.ignoreInterrupts then
      try ignoreInterrupts
      catch e =>
        reportError prog s!"cannot ignore SIGINT: {describeError e}"
        return exitFail
    teeFiles prog opts files

/-- Standalone entry point for `tee`. -/
abbrev TeeApplet := AppletTag "tee" runTee

end Lutils
