-- SPDX-License-Identifier: Apache-2.0
/- Shared copy operations. -/
import Lutils.Shared.Common
import Lutils.Shared.Path
import Lutils.Shared.PathQuote
import Lutils.Shared.Remove
import Std.Data.HashMap

namespace Lutils

open System (FilePath)

inductive CopyConflict where
  | sameFile
  | insideSource

/-- The path-safety decision is pure once both paths have been resolved. -/
def classifyCopyTarget (source target : FilePath) (kind : IO.FS.FileType) :
    Option CopyConflict :=
  if source == target then some .sameFile
  else
    match kind with
    | .dir =>
        if source.components.isPrefixOf target.components then some .insideSource
        else none
    | _ => none

/-- A rejected identical target cannot be mistaken for a safe copy. -/
theorem classifyCopyTarget_self (source : FilePath) (kind : IO.FS.FileType) :
    classifyCopyTarget source source kind = some .sameFile := by
  simp [classifyCopyTarget]

/-- A safe result certifies that the source and destination differ. -/
theorem classifyCopyTarget_none_ne (source target : FilePath)
    (kind : IO.FS.FileType)
    (h : classifyCopyTarget source target kind = none) : source ≠ target := by
  intro same
  subst target
  simp [classifyCopyTarget_self] at h

/-- Every proper descendant of a directory source is rejected. -/
theorem classifyCopyTarget_dir_descendant (source target : FilePath)
    (different : (source == target) = false)
    (inside : source.components.isPrefixOf target.components = true) :
    classifyCopyTarget source target .dir = some .insideSource := by
  simp [classifyCopyTarget, different, inside]

/-- Directory copies classified as safe do not recurse into the source. -/
theorem classifyCopyTarget_none_not_inside (source target : FilePath)
    (h : classifyCopyTarget source target .dir = none) :
    source.components.isPrefixOf target.components = false := by
  by_cases same : source == target
  · simp [classifyCopyTarget, same] at h
  · cases inside : source.components.isPrefixOf target.components with
    | false => rfl
    | true => simp [classifyCopyTarget, same, inside] at h

inductive CopyLinks where
  | reject -- Keep the cross-device mv fallback conservative.
  | preserve
  | follow
  | arguments -- Follow only symlinks supplied on the command line.
  deriving BEq

inductive CopyPolicy where
  | overwrite
  | noClobber
  | interactive
  deriving BEq

private inductive CopyTarget where
  | sameFile
  | current
  | regular
  | other
  deriving BEq, Inhabited

@[extern "lu_copy_target"] private opaque inspectCopyTarget
    (input output : @& IO.FS.Handle) (update : Bool) : IO CopyTarget

/-- Keep constructor order in sync with the mode argument to cp_finish_fd. -/
inductive CopyMode where
  | masked -- Source permissions filtered by umask.
  | preserve
  | defaults -- --no-preserve=mode uses ordinary creation permissions.
  deriving BEq, Inhabited

/-- The hard-link table spans all operands in a single cp invocation. -/
structure CopyAttributes where
  mode : CopyMode := .masked
  linkSource : Bool := false
  owner : Bool := false
  timestamps : Bool := false
  hardLinks : Option (IO.Ref (Std.HashMap String FilePath)) := none
  cloneAuto : Bool := false
  verbose : Bool := false

private opaque CopyStatImpl : NonemptyType.{0}
private def CopyStat := CopyStatImpl.type
private instance : Nonempty CopyStat := CopyStatImpl.property

@[extern "lu_cp_stat_path"] private opaque copyStatPath (path : @& String)
    (follow : Bool) : IO CopyStat
@[extern "lu_cp_stat_handle"] private opaque copyStatHandle
    (input : @& IO.FS.Handle) : IO CopyStat
@[extern "lu_cp_key"] private opaque copyKey (source : @& CopyStat) : IO String
@[extern "lu_cp_create"] private opaque createCopyFile
    (input : @& IO.FS.Handle) (path : @& String) : IO (Option IO.FS.Handle)
@[extern "lu_cp_clone"] private opaque tryCopyClone (input output : @& IO.FS.Handle) : IO Bool
@[extern "lu_cp_finish_file"] private opaque finishCopyFile (source : @& CopyStat)
    (output : @& IO.FS.Handle) (created : Bool) (mode : CopyMode)
    (owner timestamps : Bool) : IO Unit
@[extern "lu_cp_finish_dir"] private opaque finishCopyDir (source : @& CopyStat)
    (path : @& String) (created : Bool) (mode : CopyMode)
    (owner timestamps : Bool) : IO Unit
@[extern "lu_cp_finish_link"] private opaque finishCopyLink (source : @& CopyStat)
    (path : @& String) (owner timestamps : Bool) : IO Unit
@[extern "lu_mkdir_mode"] private opaque createCopyDir (path : @& String)
    (mode : UInt32) (parents : Bool) : IO Unit

@[extern "lu_readlink"] private opaque copyLinkBytes (path : @& String) : IO ByteArray
@[extern "lu_cp_symlink"] private opaque createCopyLink
    (target : @& ByteArray) (path : @& String) : IO Bool
@[extern "lu_mv_same_file"] private opaque sameLinkEntry
    (src dst : @& String) (followSource : Bool) : IO Bool

private def reportCopy (prog : String) (src dst : FilePath) (dir : Bool := false) : IO Unit := do
  let unicode ← unicodeLocale
  let target := shellQuotePath dst.toString unicode
  if prog == "mv" && dir then
    IO.println s!"created directory {target}"
  else
    let action := if prog == "mv" then "copied " else ""
    IO.println s!"{action}{shellQuotePath src.toString unicode} -> {target}"

private def copyLinkEntry (prog : String) (src dst : FilePath) (source : IO.FS.Metadata)
    (policy : CopyPolicy) (update verbose : Bool) (create : FilePath → IO Bool) : IO UInt32 := do
  if ← create dst then
    if verbose then reportCopy prog src dst
    return exitOk
  if policy == .noClobber then return exitOk
  let dest ← dst.symlinkMetadata
  -- Never replace the source entry or its regular-file referent.
  if ← sameLinkEntry src.toString dst.toString (source.type == .file || dest.type != .symlink) then
    reportError prog s!"'{src}' and '{dst}' are the same file"
    return exitFail
  if update && compare source.modified dest.modified != .gt then return exitOk
  if !(← confirmIf (policy == .interactive) s!"{prog}: overwrite '{dst}'? ") then
    return exitFail
  -- Stage the replacement beside dst. Never unlink dst or write through it.
  let suffix := hexEncode (← IO.getRandomBytes 16)
  let tmp := dst.parent.getD "." / s!".lutils-cp-{suffix}"
  unless ← create tmp do throw (IO.userError "File exists")
  try
    IO.FS.rename tmp dst
  catch e =>
    IO.FS.removeFile tmp
    throw e
  if verbose then reportCopy prog src dst
  return exitOk

/-- Archive aliases link to a prior destination. Only -l links to the source. -/
private def linkToPrior (prior dst : FilePath) : IO Bool := do
  try
    IO.FS.hardLink prior dst
    return true
  catch e =>
    if let .alreadyExists .. := e then
      return ← sameLinkEntry prior.toString dst.toString false
    throw e

/-- Create new files exclusively. On a collision, open without truncating and
check the handles we will actually use, including for recursive copies. -/
private def copyFile (prog : String) (src dst : FilePath) (policy : CopyPolicy)
    (update : Bool) (attrs : CopyAttributes) : IO UInt32 := do
  let input ← IO.FS.Handle.mk src .read
  let source ← copyStatHandle input
  let key ← if attrs.hardLinks.isSome then copyKey source else pure ""
  if let some table := attrs.hardLinks then
    if let some prior := (← table.get)[key]? then
      return ← copyLinkEntry prog src dst (← src.metadata) policy update attrs.verbose (linkToPrior prior)
  let opened ← createCopyFile input dst.toString
  let output ← match opened with
    | some handle => pure handle
    | none =>
        if policy == .noClobber then return exitOk
        -- Do not create a dangling link's referent when opening in append mode.
        discard dst.metadata
        let handle ← IO.FS.Handle.mk dst .append
        let target ← inspectCopyTarget input handle update
        if target == .sameFile then
          reportError prog s!"'{src}' and '{dst}' are the same file"
          return exitFail
        if target == .current then return exitOk
        if !(← confirmIf (policy == .interactive) s!"{prog}: overwrite '{dst}'? ") then
          return exitFail
        if target == .regular then
          handle.rewind
          handle.truncate
        pure handle
  let cloned ← if attrs.cloneAuto && opened.isSome then tryCopyClone input output else pure false
  unless cloned do
    repeat
      let chunk ← input.read 65536
      if chunk.isEmpty then break
      output.write chunk
    output.flush
  finishCopyFile source output opened.isSome attrs.mode attrs.owner attrs.timestamps
  if attrs.verbose then reportCopy prog src dst
  if !key.isEmpty then
    if let some table := attrs.hardLinks then
      let dest ← IO.FS.realPath dst
      table.modify (·.insert key dest)
  return exitOk

partial def copyRecursive (prog : String) (src dst : FilePath)
    (policy : CopyPolicy := .overwrite) (update : Bool := false)
    (links : CopyLinks := .reject) (recursive : Bool := true)
    (attrs : CopyAttributes := {}) (ancestors : List FilePath := []) : IO UInt32 := do
  let follow := links == .follow || (links == .arguments && ancestors.isEmpty)
  let stat := if follow then src.metadata else src.symlinkMetadata
  match ← stat.toBaseIO with
  | .error e =>
      reportError prog s!"cannot stat '{src}': {describeError e}"
      return exitFail
  | .ok md =>
      try
        if md.type == .symlink && links != .reject then
          let source ← copyStatPath src.toString false
          let target := (← copyLinkBytes src.toString).push 0
          return ← copyLinkEntry prog src dst md policy update attrs.verbose fun path => do
            unless ← createCopyLink target path.toString do return false
            finishCopyLink source path.toString attrs.owner attrs.timestamps
            return true
        if md.type == .file && attrs.linkSource then
          -- A source link shares metadata. Applying copy attributes here would
          -- change the caller's original file.
          let prior ← if follow then IO.FS.realPath src else pure src
          return ← copyLinkEntry prog src dst md policy update attrs.verbose (linkToPrior prior)
        if md.type == .dir && !recursive then
          reportError prog s!"-r not specified; omitting directory '{src}'"
          return exitFail
        let mut parents := ancestors
        if links != .reject && (ancestors.isEmpty || md.type == .dir) then
          let source ← IO.FS.realPath src
          -- A followed directory can lead back to an ancestor or into the
          -- output tree. Independent aliases in sibling subtrees are fine.
          if ancestors.contains source then
            reportError prog s!"cannot copy cyclic symbolic link '{src}'"
            return exitFail
          match classifyCopyTarget source (← prospectiveRealPath dst) md.type with
          | some .sameFile =>
              if policy == .noClobber && md.type == .file then return exitOk
              reportError prog s!"'{src}' and '{dst}' are the same file"
              return exitFail
          | some .insideSource =>
              reportError prog s!"cannot copy '{src}' into itself, '{dst}'"
              return exitFail
          | none => parents := source :: ancestors
        if md.type == .dir then
          -- The user's directory operand was handled by the caller. A link at
          -- the computed entry must not redirect a recursive merge elsewhere.
          let source ← copyStatPath src.toString follow
          let created ← match ← dst.symlinkMetadata.toBaseIO with
            | .ok dest =>
                if dest.type != .dir then
                  reportError prog s!"cannot overwrite non-directory '{dst}' with directory '{src}'"
                  return exitFail
                pure false
            | .error (.noFileOrDirectory ..) =>
                createCopyDir dst.toString 0o700 false
                pure true
            | .error e => throw e
          if created && attrs.verbose then reportCopy prog src dst true
          let mut status := exitOk
          for entry in ← src.readDir do
            let code ← copyRecursive prog entry.path (dst / entry.fileName)
              policy update links recursive attrs parents
            if code != exitOk then status := exitFail
          -- Delay restoring read-only modes and timestamps until all children exist.
          finishCopyDir source dst.toString created attrs.mode attrs.owner attrs.timestamps
          return status
        else if md.type == .file then
          copyFile prog src dst policy update attrs
        else
          reportError prog s!"cannot copy special file '{src}'"
          return exitFail
      catch e =>
        reportError prog s!"cannot copy '{src}' to '{dst}': {describeError e}"
        return exitFail

end Lutils
