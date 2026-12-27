-- SPDX-License-Identifier: Apache-2.0
/- Rm utility implementation. -/
import Lutils.Shared.Common
import Lutils.Shared.Path
import Lutils.Shared.Remove

namespace Lutils

open System (FilePath)

namespace Rm

structure Options where
  recursive : Bool := false
  force : Bool := false
  interactive : Bool := false
  dirOnly : Bool := false
  verbose : Bool := false
  oneFileSystem : Bool := false
  preserveAll : Bool := false
  files : List String := []
  deriving DecidableEq

private def option (opts : Options) (flag : String) : Except String Options :=
  match flag with
  | "r" | "R" | "--recursive" => .ok { opts with recursive := true }
  | "f" | "--force" => .ok { opts with force := true, interactive := false }
  | "i" | "--interactive" => .ok { opts with interactive := true, force := false }
  | "--interactive=never" => .ok { opts with interactive := false }
  | "d" | "--dir" => .ok { opts with dirOnly := true }
  | "v" | "--verbose" => .ok { opts with verbose := true }
  | "--one-file-system" => .ok { opts with oneFileSystem := true }
  | "--preserve-root=all" => .ok { opts with preserveAll := true }
  -- The root directory is always protected.
  | "--preserve-root" | "--no-preserve-root" => .ok opts
  | _ => .error s!"invalid option -- '{flag}'"

def parse (args : List String) : Except String Options := do
  let (before, positional) := splitDoubleDash args
  let mut opts : Options := {}
  for arg in before do
    if arg.startsWith "--" then
      opts ← option opts arg
    else if arg.startsWith "-" && arg != "-" then
      for c in arg.toList.drop 1 do
        opts ← option opts (String.singleton c)
    else
      opts := { opts with files := arg :: opts.files }
  return { opts with files := opts.files.reverse ++ positional }

#guard parse ["-i", "--interactive=never", "x"] = .ok { files := ["x"] }
#guard parse ["-f", "--interactive=never"] = .ok { force := true }
#guard parse ["--interactive=never", "-i"] = .ok { interactive := true }
#guard parse ["-r", "dir", "--one-file-system", "--preserve-root=all", "--", "-f"] =
  .ok { recursive := true, oneFileSystem := true, preserveAll := true, files := ["dir", "-f"] }

/-- Record each operand's device independently. Follow links in its parent path
but inspect the operand itself without following a final symlink. -/
private def boundaryFor (prog : String) (opts : Options) (entry : FilePath) :
    IO (Option RemovalBoundary) := do
  unless opts.preserveAll || (opts.recursive && opts.oneFileSystem) do return some {}
  try
    let file ← FileStat.read entry.toString false
    let boundary : RemovalBoundary := ⟨some file.device, opts.oneFileSystem⟩
    if opts.preserveAll then
      let parent ← FileStat.read (entry.parent.getD ".").toString true
      if boundary.crosses parent.device then
        reportError prog s!"skipping '{entry}', since it's on a different device"
        reportError prog "and --preserve-root=all is in effect"
        return none
    return some boundary
  catch e =>
    reportError prog s!"cannot remove '{entry}': {describeError e}"
    return none

end Rm

def runRm : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "rm [OPTION]... FILE..." args then
    return code
  let opts ← match Rm.parse args with
    | .ok opts => pure opts
    | .error message =>
      reportError prog message
      return exitFail
  if opts.files.isEmpty then
    if opts.force then return exitOk
    reportError prog "missing operand"
    IO.eprintln s!"Try '{prog} --help' for more information."
    return exitFail
  let mut status := exitOk
  for f in opts.files do
    let leaf := baseNameOf f
    if leaf == "/" || leaf == "." || leaf == ".." then
      reportError prog s!"refusing to remove '{f}'"
      status := exitFail
      continue
    -- A trailing slash makes even lstat follow the final symlink. Require
    -- a directory while inspecting the entry itself, before descending.
    let p : FilePath := f
    let entry : FilePath := stripTrailingSlashes f
    match ← entry.symlinkMetadata.toBaseIO with
    | .error e =>
        if !opts.force then
          reportError prog s!"cannot remove '{f}': {describeError e}"
          status := exitFail
    | .ok md =>
        if f.endsWith '/' && md.type != .dir then
          reportError prog s!"cannot remove '{f}': Not a directory"
          status := exitFail
          continue
        if md.type == .dir && !opts.recursive && !opts.dirOnly then
          reportError prog s!"cannot remove '{f}': Is a directory"
          status := exitFail
          continue
        let some boundary ← Rm.boundaryFor prog opts entry | do
          status := exitFail
          continue
        if opts.recursive then
          let code ← removeRecursive prog opts.force opts.interactive opts.verbose p boundary
          if code != exitOk then status := exitFail
        else if md.type == .dir then
          try
            if (← boundary.confirmRemoval opts.interactive p s!"{prog}: remove directory '{f}'? ") then
              IO.FS.removeDir p
              reportRemoved opts.verbose true p
          catch e =>
            reportError prog s!"cannot remove '{f}': {describeError e}"
            status := exitFail
        else
          try
            if (← boundary.confirmRemoval opts.interactive p s!"{prog}: remove '{f}'? ") then
              IO.FS.removeFile p
              reportRemoved opts.verbose false p
          catch e =>
            if opts.force then
              if let .noFileOrDirectory .. := e then continue
            reportError prog s!"cannot remove '{f}': {describeError e}"
            status := exitFail
  return status

/-- Standalone entry point for `rm`. -/
abbrev RmApplet := AppletTag "rm" runRm

end Lutils
