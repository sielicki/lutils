-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
import Lutils.Shared.Link
import Lutils.Shared.PathQuote

namespace Lutils
namespace Rmdir

structure Options where
  parents : Bool := false
  verbose : Bool := false
  ignoreNonEmpty : Bool := false
  deriving DecidableEq

def short (opts : Options) (c : Char) : Except String Options :=
  if c = 'p' then .ok { opts with parents := true }
  else if c = 'v' then .ok { opts with verbose := true }
  else .error s!"invalid option -- '{c}'"

/-- The first unrecognized flag in a group rejects the whole group. -/
theorem invalid_group (before after : List Char) (initial opts : Options) (c : Char)
    (valid : before.foldlM short initial = .ok opts) (hp : c ≠ 'p') (hv : c ≠ 'v') :
    (before ++ c :: after).foldlM short initial = .error s!"invalid option -- '{c}'" := by
  rw [List.foldlM_append, valid]
  change (c :: after).foldlM short opts = _
  have rejected : short opts c = .error s!"invalid option -- '{c}'" := by simp [short, hp, hv]
  simp only [List.foldlM_cons, rejected, Bind.bind, Except.bind]

def parse (args : List String) : Except String (Options × List String) := do
  let (before, positional) := splitDoubleDash args
  let mut opts : Options := {}
  let mut dirsRev : List String := []
  for arg in before do
    match arg with
    | "--parents" => opts := { opts with parents := true }
    | "--verbose" => opts := { opts with verbose := true }
    | "--ignore-fail-on-non-empty" => opts := { opts with ignoreNonEmpty := true }
    | _ =>
      if arg.startsWith "--" then throw s!"unrecognized option '{arg}'"
      if arg.startsWith "-" && arg != "-" then
        opts ← arg.toList.tail.foldlM short opts
      else
        dirsRev := arg :: dirsRev
  let dirs := dirsRev.reverse ++ positional
  if dirs.isEmpty then throw "missing operand"
  return (opts, dirs)

#guard parse ["a/b", "-vpv", "--", "-pv"] = .ok (⟨true, true, false⟩, ["a/b", "-pv"])
#guard parse ["--parents", "--verbose", "--ignore-fail-on-non-empty", "-"] =
  .ok (⟨true, true, true⟩, ["-"])
#guard parse ["a", "-vxp"] = .error "invalid option -- 'x'"
#guard parse ["-pv", "--"] = .error "missing operand"

-- Preserve the operand as written for the first attempt. For each subsequent
-- attempt, drop the last component and the slashes that separated it.
def parent? (path : String) : Option String :=
  let prefixPath := (path.dropEndWhile '/').dropEndWhile (· != '/')
  let parent := (prefixPath.dropEndWhile '/').copy
  if parent.isEmpty then none else some parent

#guard parent? "a//b/c///" == some "a//b"
#guard parent? "a//b" == some "a"
#guard parent? "a/" == none
#guard parent? "/" == none

private def failure? (opts : Options) (ancestor : Bool) (name : String)
    (e : IO.Error) : Option String :=
  let action := if ancestor then "failed to remove directory" else "failed to remove"
  match e with
  | .unsatisfiedConstraints .. =>
    if opts.ignoreNonEmpty then none else some s!"{action} {name}: Directory not empty"
  | .inappropriateType _ Errno.enotdir _ => some s!"failed to remove {name}: Not a directory"
  | _ => some s!"{action} {name}: {describeError e}"

def remove (prog : String) (opts : Options) (dirs : List String) : IO UInt32 := do
  let unicode ← unicodeLocale
  let mut status := exitOk
  for dir in dirs do
    let mut target := dir
    repeat
      if opts.verbose then
        IO.println s!"{prog}: removing directory, {shellQuotePath target unicode}"
      if let .error e ← (IO.FS.removeDir target).toBaseIO then
        if let some message := failure? opts (target != dir) (shellQuotePath target unicode) e then
          reportError prog message
          status := exitFail
        break
      unless opts.parents do break
      let some parent := parent? target | break
      target := parent
  return status

end Rmdir

/-- Remove empty directories and optionally their parents, reporting each attempt with -v. -/
def runRmdir : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "rmdir [OPTION]... DIRECTORY..." args then
    return code
  match Rmdir.parse args with
  | .error msg => linkUsageError prog msg
  | .ok (opts, dirs) => Rmdir.remove prog opts dirs

/-- Standalone entry point for `rmdir`. -/
abbrev RmdirApplet := AppletTag "rmdir" runRmdir

end Lutils
