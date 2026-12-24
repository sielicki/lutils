import Lutils.Printenv.Main

namespace Lutils


private def assignment? (s : String) : Option (String × String) :=
  match s.splitOn "=" with
  | name :: part :: rest => some (name, "=".intercalate (part :: rest))
  | _ => none

def runEnv : Applet := fun prog args => do
  let mut rest := args
  let mut inheritVars := true
  let mut changes : Array (String × Option String) := #[]
  while !rest.isEmpty do
    match rest with
    | "--help" :: _ => return ← helpAndExit prog "env [-i] [-u NAME] [NAME=VALUE]... [COMMAND ...]"
    | "--version" :: _ => return ← versionAndExit prog
    | "--" :: more =>
        rest := more
        break
    | "-i" :: more | "--ignore-environment" :: more =>
        inheritVars := false
        rest := more
    | "-u" :: name :: more | "--unset" :: name :: more =>
        changes := changes.push (name, none)
        rest := more
    | option :: _ =>
        if option.startsWith "-" then
          reportError prog s!"invalid option '{option}'"
          return 125
        break
    | [] => break
  while !rest.isEmpty do
    let entry :: more := rest | break
    let some (name, value) := assignment? entry | break
    if name.isEmpty then
      reportError prog "empty variable name"
      return 125
    changes := changes.push (name, some value)
    rest := more
  if let cmd :: argv := rest then
    try
      let child ← IO.Process.spawn { cmd, args := argv.toArray, inheritEnv := inheritVars, env := changes }
      return ← child.wait
    catch e =>
      reportFileError prog cmd e
      if let .noFileOrDirectory .. := e then return 127
      return 126
  let mut entries : List String := []
  if inheritVars then
    let some current ← readEnviron | do
      reportError prog "cannot enumerate the environment"
      return 125
    entries := current
  for (name, value) in changes do
    entries := entries.filter fun item => !item.startsWith (name ++ "=")
    if let some v := value then entries := entries ++ [name ++ "=" ++ v]
  for entry in entries do IO.println entry
  return exitOk

/-- Multicall registration for `env`. -/
abbrev EnvApplet := AppletTag "env" runEnv

end Lutils
