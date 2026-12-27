-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.LinuxMount

namespace Lutils

open Linux

private inductive MountError where
  | usage
  | option (message : String)

-- Only accept listing requests. Repeating the type option replaces its value.
private def mountTypes (args : List String) (types : Option String := none) :
    Except MountError (Option String) :=
  match args with
  | [] | ["--"] => .ok types
  | "--" :: _ => .error .usage
  | "-t" :: names :: rest | "--types" :: names :: rest => mountTypes rest (some names)
  | ["-t"] => .error (.option "option requires an argument -- 't'")
  | ["--types"] => .error (.option "option '--types' requires an argument")
  | arg :: rest =>
      if arg.startsWith "--types=" then mountTypes rest (some (arg.drop 8).copy)
      else if arg.startsWith "-t" then mountTypes rest (some (arg.drop 2).copy)
      else if arg.startsWith "--" then .error (.option s!"unrecognized option '{arg}'")
      else if arg.startsWith "-" && arg != "-" then
        .error (.option s!"invalid option -- '{(arg.drop 1).take 1}'")
      else .error .usage

/-- A later --types supersedes any number of -t values, preserving errors in the tail. -/
private theorem mountTypes_override (earlier : List String) (names : String) (rest : List String)
    (initial : Option String) :
    mountTypes (earlier.flatMap (fun s => ["-t", s]) ++ "--types" :: names :: rest) initial =
      mountTypes rest (some names) := by
  induction earlier generalizing initial with
  | nil => rfl
  | cons first _ ih => exact ih (some first)

#guard (mountTypes ["-tproc", "--types=sysfs", "--"]).toOption == some (some "sysfs")
#guard (mountTypes ["--types="]).toOption == some (some "")
#guard (mountTypes ["-t", "--"]).toOption == some (some "--")
#guard match mountTypes ["source", "-t"] with
  | .error .usage => true
  | _ => false
example : mountTypes ["--", "--unknown"] = .error .usage := rfl
example : mountTypes ["-t"] = .error (.option "option requires an argument -- 't'") := rfl
example : mountTypes ["--types"] = .error (.option "option '--types' requires an argument") := rfl

private def mountTypeFilter (types : Option String) : String → Bool :=
  match types with
  | none => fun _ => true
  | some pattern =>
      -- A leading "no" negates the list. Within the list the first match wins.
      let negate := pattern.startsWith "no"
      let names := (if negate then (pattern.drop 2).copy else pattern).splitOn ","
      fun kind => Id.run do
        let kind := kind.toLower
        for name in names do
          if name.startsWith "no" && (name.drop 2).copy.toLower == kind then return false
          if name.toLower == kind then return !negate
        return negate

/-- List mounts in kernel order, optionally filtering by a comma-separated list of filesystem types. -/
def runMount : Applet := linuxApplet "mount [-t|--types TYPE[,TYPE...]]" fun args => do
  let types ← match mountTypes args with
    | .ok types => pure types
    | .error .usage => usageError
    | .error (.option message) =>
      throw (IO.userError s!"{message}\nTry 'mount --help' for more information.")
  let includeType := mountTypeFilter types
  for line in ← rows "/proc/self/mounts" do
    let src :: target :: kind :: opts :: _ := wordsOf line | continue
    unless includeType kind do continue
    IO.println s!"{mountName src} on {mountName target} type {kind} ({opts})"
  return exitOk

abbrev MountApplet := AppletTag "mount" runMount

end Lutils
