-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Link

namespace Lutils

/-- Atomically create a private entry. Only a collision returns false. -/
@[extern "lu_mktemp_exclusive"] private opaque createPrivate (path : @& String)
    (directory : Bool) : IO Bool

private def nameAlphabet : Array Char :=
  "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789".toList.toArray

/-- Reject the final incomplete cycle so every character has equally many source bytes. -/
private def nameByteLimit : Nat := UInt8.size / nameAlphabet.size * nameAlphabet.size

private def nameChar? (byte : UInt8) : Option Char :=
  if byte.toNat < nameByteLimit then nameAlphabet[byte.toNat % nameAlphabet.size]? else none

#guard nameChar? 0 == some 'a' && nameChar? 247 == some '9' && nameChar? 248 == none
#guard (let selected := (List.range UInt8.size).filterMap fun n => nameChar? n.toUInt8
        selected.length == 248 && nameAlphabet.all (fun c => selected.count c == 4))

private def randomNamePart (count : Nat) : IO String := do
  let mut name := ""
  while name.length < count do
    let bytes ← IO.getRandomBytes (count - name.length).toUSize
    if bytes.isEmpty then throw (IO.userError "short random read")
    for byte in bytes do
      if let some c := nameChar? byte then name := name.push c
  return name

private structure TempTemplate where
  start : String
  width : Nat
  tail : String
  deriving BEq

private inductive TemplateError where
  | invalidSuffix (tail : String)
  | tooFewXs

/-- Only the final run of Xs is eligible, even if an earlier run is longer. -/
private def parseTempTemplate (template : String) : Except TemplateError TempTemplate :=
  let (tailRev, rest) := template.toList.reverse.span (· != 'X')
  let (xs, headRev) := rest.span (· == 'X')
  let tail := String.ofList tailRev.reverse
  if xs.isEmpty then .error .tooFewXs
  else if tail.contains '/' then .error (.invalidSuffix tail)
  else if xs.length < 3 then .error .tooFewXs
  else .ok ⟨String.ofList headRev.reverse, xs.length, tail⟩

/-- Randomization always replaces at least three characters in the final path component. -/
private theorem parseTempTemplate_valid (template : String) (parts : TempTemplate)
    (h : parseTempTemplate template = .ok parts) :
    3 ≤ parts.width ∧ parts.tail.contains '/' = false := by
  simp only [parseTempTemplate] at h
  repeat' split at h
  all_goals cases h
  simp_all

#guard (parseTempTemplate "XXX").toOption == some ⟨"", 3, ""⟩
#guard (parseTempTemplate "sub/XXX.data.XXXX.txt").toOption == some ⟨"sub/XXX.data.", 4, ".txt"⟩
#guard match parseTempTemplate "XXX-last-XX" with
  | .error .tooFewXs => true
  | _ => false
#guard match parseTempTemplate "dir.X/file" with
  | .error (.invalidSuffix "/file") => true
  | _ => false
#guard match parseTempTemplate "dir/file" with
  | .error .tooFewXs => true
  | _ => false

private def maxCreateAttempts : Nat := 128

private def createFromTemplate (template : String) (directory : Bool) : IO String := do
  let parts ← match parseTempTemplate template with
    | .error (.invalidSuffix tail) =>
      throw (IO.userError s!"invalid suffix {← linkQuote tail}, contains directory separator")
    | .error .tooFewXs =>
      throw (IO.userError s!"too few X's in template {← linkQuote template}")
    | .ok parts => pure parts
  try
    for _ in [:maxCreateAttempts] do
      let path := parts.start ++ (← randomNamePart parts.width) ++ parts.tail
      if ← createPrivate path directory then return path
    throw (IO.userError "File exists")
  catch e =>
    let kind := if directory then "directory" else "file"
    throw (IO.userError s!"failed to create {kind} via template {← linkQuote template}: {describeError e}")

/-- Use the runtime's temporary directory for default names and the specified
path for explicit templates, replacing the last run of at least three Xs. -/
def runMktemp : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "mktemp [-d] [-t | -p DIR | --tmpdir[=DIR]] [TEMPLATE]" args then return code
  let (before, after) := splitDoubleDash args
  let mut directory := false
  let mut templates := []
  let mut tmpdir : Option String := none
  let mut legacy := false
  let mut needDir := false
  for arg in before do
    if needDir then
      tmpdir := some arg
      needDir := false
    else if arg == "-t" then legacy := true
    else if arg == "-p" then needDir := true
    else if arg.startsWith "-p" then tmpdir := some (arg.drop 2).copy
    else if arg == "--tmpdir" then tmpdir := some ""
    else if arg.startsWith "--tmpdir=" then tmpdir := some (arg.drop 9).copy
    else if arg == "-d" || arg == "--directory" then
      directory := true
    else if arg.startsWith "-" && arg != "-" then
      reportError prog s!"unsupported option '{arg}'"
      return exitFail
    else
      templates := arg :: templates
  try
    if needDir then throw (IO.userError "missing directory after -p")
    let names := templates.reverse ++ after
    if names.length > 1 then
        reportError prog "too many templates"
        IO.eprintln s!"Try '{prog} --help' for more information."
        return exitFail
    let mut template := names.headD "tmp.XXXXXXXXXX"
    if legacy || tmpdir.isSome || names.isEmpty then
      if legacy && template.contains '/' then
        throw (IO.userError "template must not contain directory separators with -t")
      if template.startsWith "/" then
        throw (IO.userError "template must be relative with --tmpdir")
      let env := (← IO.getEnv "TMPDIR").getD ""
      let mut base := tmpdir.getD ""
      if base.isEmpty || (legacy && !env.isEmpty) then base := env
      if base.isEmpty then base := "/tmp"
      template := ((System.FilePath.mk base) / template).toString
    IO.println (← createFromTemplate template directory)
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `mktemp`. -/
abbrev MktempApplet := AppletTag "mktemp" runMktemp

end Lutils
