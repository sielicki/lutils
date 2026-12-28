-- SPDX-License-Identifier: Apache-2.0
import Lutils.Env.Split
import Lutils.Printenv.Main
import Lutils.Shared.ExecStatus
import Lutils.Shared.PathQuote
import Std.Data.HashMap

namespace Lutils

namespace Env

structure Options where
  clear : Bool := false
  unsets : Array String := #[]
  nul : Bool := false
  directory : Option String := none
  debug : Bool := false

private def usageError (msg : String) : String :=
  msg ++ "\nTry 'env --help' for more information."

/-- Expand only the current option. A value-taking short option consumes the
remainder of its cluster, even if it looks like another option. -/
def optionWords (arg : String) : List String := Id.run do
  for long in ["--unset", "--chdir", "--split-string"] do
    if arg.startsWith (long ++ "=") then return [long, (arg.drop (long.length + 1)).copy]
  if arg.startsWith "--" || !arg.startsWith "-" || arg == "-" then return [arg]
  let mut flags := []
  let mut rest := (arg.drop 1).toString.toList
  for _ in [:rest.length] do
    let c :: more := rest | break
    flags := ("-" ++ String.singleton c) :: flags
    if "uCS".contains c then
      if !more.isEmpty then flags := String.ofList more :: flags
      break
    rest := more
  return flags.reverse

def assignment? (s : String) : Option (String × String) :=
  match s.splitOn "=" with
  | name :: part :: rest => some (name, "=".intercalate (part :: rest))
  | _ => none

abbrev Changes := Array (String × Option String)

/-- Consume just the leading assignments. Keep the child's argv opaque. -/
def operands (opts : Options) (args : List String) :
    Except String (Bool × Changes × List String) := do
  let dash := args.head? == some "-"
  let inheritVars := !opts.clear && !dash
  let mut changes : Changes := #[]
  if inheritVars then
    for name in opts.unsets do
      if name.isEmpty || name.contains '=' then
        throw s!"cannot unset '{name}': Invalid argument"
      changes := changes.push (name, none)
  let mut rest := if dash then args.drop 1 else args
  for entry in rest do
    let some (name, value) := assignment? entry | break
    if name.isEmpty then throw "empty variable name"
    changes := changes.push (name, some value)
    rest := rest.drop 1
  return (inheritVars, changes, rest)

def validate (opts : Options) (command : List String) : Except String Unit :=
  if opts.nul && !command.isEmpty then
    .error (usageError "cannot specify --null (-0) with command")
  else if opts.directory.isSome && command.isEmpty then
    .error (usageError "must specify command with --chdir (-C)")
  else .ok ()

theorem validate_iff (opts : Options) (command : List String) :
    validate opts command = .ok () ↔
      (opts.nul = true → command = []) ∧ (opts.directory.isSome = true → command ≠ []) := by
  cases command with
  | nil => cases h : opts.directory <;> simp [validate, h]
  | cons _ _ => cases h : opts.nul <;> simp [validate, h]

/-- Replacements retain their original slot. Unsetting before a new assignment
instead puts the new entry after the remaining inherited entries. -/
def environment (entries : List String) (changes : Changes) : Array String := Id.run do
  let mut positions : Std.HashMap String Nat := {}
  let mut rows := entries.toArray
  for entry in entries, i in [:entries.length] do
    if let some (name, _) := assignment? entry then positions := positions.insert name i
  for (name, value) in changes do
    match value, positions[name]? with
    | some v, some i => rows := rows.setIfInBounds i (name ++ "=" ++ v)
    | some v, none =>
      positions := positions.insert name rows.size
      rows := rows.push (name ++ "=" ++ v)
    | none, some i =>
      positions := positions.erase name
      rows := rows.setIfInBounds i ""
    | none, none => pure ()
  return rows.filter (!·.isEmpty)

#guard optionWords "-ivS-i A=x" == ["-i", "-v", "-S", "-i A=x"]
#guard optionWords "--chdir=a=b" == ["--chdir", "a=b"]
#guard (operands {} ["-", "A=b=c", "cmd", "--help", "B=c"]).toOption ==
  some (false, #[("A", some "b=c")], ["cmd", "--help", "B=c"])
#guard environment ["A=1", "B=2"] #[("A", some "3")] == #["A=3", "B=2"]
#guard environment ["A=1", "B=2"] #[("A", none), ("A", some "3")] == #["B=2", "A=3"]

private def quoted (unicode : Bool) (value : String) : String :=
  if unicode then "‘" ++ value ++ "’" else "'" ++ value ++ "'"

private def splitArgs (raw : String) (debug unicode : Bool) : IO (List String) := do
  let parts ← IO.ofExcept (splitParts raw)
  let lookup := fun (name : String) => do
    let value ← IO.getEnv name
    if debug then
      let reference := "${" ++ name ++ "}"
      match value with
      | some v => IO.eprintln s!"expanding {reference} into {quoted unicode v}"
      | none => IO.eprintln s!"replacing {reference} with empty string"
    pure value
  let words ← expand lookup parts
  if debug then
    if let first :: rest := words then
      IO.eprintln s!"split -S:  {quoted unicode (raw.dropWhile isAsciiSpace).copy}"
      IO.eprintln s!" into:     {quoted unicode first}"
      for word in rest do IO.eprintln s!"     &     {quoted unicode word}"
  return words

private def execute (prog : String) (opts : Options) (args : List String) (unicode : Bool) :
    IO UInt32 := do
  let (inheritVars, changes, command) ← IO.ofExcept (operands opts args)
  if opts.debug then
    if !inheritVars then IO.eprintln "clearing environment"
    for (name, value) in changes do
      match value with
      | none => IO.eprintln s!"unsetting: {quoted unicode name}"
      | some v => IO.eprintln ("setting:   " ++ quoted unicode (name ++ "=" ++ v))
  IO.ofExcept (validate opts command)
  let cmd :: argv := command | do
    let mut entries := []
    if inheritVars then
      let some current ← readEnviron | throw (IO.userError "cannot enumerate the environment")
      entries := current
    let sep := if opts.nul then "\x00" else "\n"
    for entry in environment entries changes do putStr (entry ++ sep)
    return exitOk
  if let some dir := opts.directory then
    if opts.debug then IO.eprintln s!"change dir: {quoted unicode dir}"
    try IO.Process.setCurrentDir dir catch e =>
      throw (IO.userError s!"cannot change directory to {shellQuotePath dir unicode}: {describeError e}")
  if opts.debug then
    IO.eprintln s!"executing: {quoted unicode cmd}"
    for arg in command, i in [:command.length] do IO.eprintln s!"   arg[{i}]= {quoted unicode arg}"
  try
    let child ← IO.Process.spawn { cmd, args := argv.toArray, inheritEnv := inheritVars, env := changes }
    child.wait
  catch e =>
    reportError prog s!"{shellQuotePath cmd unicode}: {describeError e}"
    return ExecStatus.ofError e

def run (prog : String) (args : List String) : IO UInt32 := do
  let mut rest := args
  let mut opts : Options := {}
  let unicode ← unicodeLocale
  repeat
    let arg :: tail := rest | break
    if arg == "-" || !arg.startsWith "-" then break
    match optionWords arg ++ tail with
    | "--help" :: _ =>
      return ← helpAndExit prog "env [-i0v] [-u NAME] [-C DIR] [-S STRING] [-] [NAME=VALUE]... [COMMAND ...]"
    | "--version" :: _ => return ← versionAndExit prog
    | "--" :: more =>
      rest := more
      break
    | "-i" :: more | "--ignore-environment" :: more =>
      opts := { opts with clear := true }
      rest := more
    | "-0" :: more | "--null" :: more =>
      opts := { opts with nul := true }
      rest := more
    | "-v" :: more | "--debug" :: more =>
      opts := { opts with debug := true }
      rest := more
    | "-u" :: name :: more | "--unset" :: name :: more =>
      opts := { opts with unsets := opts.unsets.push name }
      rest := more
    | "-C" :: dir :: more | "--chdir" :: dir :: more =>
      opts := { opts with directory := some dir }
      rest := more
    | "-S" :: raw :: more | "--split-string" :: raw :: more =>
      rest := (← splitArgs raw opts.debug unicode) ++ more
    | [opt] =>
      if ["-u", "-C", "-S"].contains opt then
        throw (IO.userError (usageError s!"option requires an argument -- '{opt.drop 1}'"))
      if ["--unset", "--chdir", "--split-string"].contains opt then
        throw (IO.userError (usageError s!"option '{opt}' requires an argument"))
      throw (IO.userError s!"invalid option '{opt}'")
    | _ => throw (IO.userError s!"invalid option '{arg}'")
  execute prog opts rest unicode

end Env

def runEnv : Applet := fun prog args => do
  try Env.run prog args catch e =>
    reportError prog (describeError e)
    return ExecStatus.wrapperFailed

abbrev EnvApplet := AppletTag "env" runEnv

end Lutils
