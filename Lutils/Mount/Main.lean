-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.LinuxMount

namespace Lutils

open Linux

private def mountOptionError (message : String) : IO (Option String) :=
  throw (IO.userError s!"{message}\nTry 'mount --help' for more information.")

-- Only accept listing requests. Repeating the type option replaces its value.
private def mountTypes (args : List String) (types : Option String) : IO (Option String) := do
  match args with
  | [] | ["--"] => return types
  | "--" :: _ => usageError
  | "-t" :: names :: rest | "--types" :: names :: rest => mountTypes rest (some names)
  | ["-t"] => mountOptionError "option requires an argument -- 't'"
  | ["--types"] => mountOptionError "option '--types' requires an argument"
  | arg :: rest =>
      if arg.startsWith "--types=" then mountTypes rest (some (arg.drop 8).copy)
      else if arg.startsWith "-t" then mountTypes rest (some (arg.drop 2).copy)
      else if arg.startsWith "--" then mountOptionError s!"unrecognized option '{arg}'"
      else if arg.startsWith "-" && arg != "-" then
        mountOptionError s!"invalid option -- '{(arg.drop 1).take 1}'"
      else usageError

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
  let includeType := mountTypeFilter (← mountTypes args none)
  for line in ← rows "/proc/self/mounts" do
    let src :: target :: kind :: opts :: _ := wordsOf line | continue
    unless includeType kind do continue
    IO.println s!"{mountName src} on {mountName target} type {kind} ({opts})"
  return exitOk

abbrev MountApplet := AppletTag "mount" runMount

end Lutils
