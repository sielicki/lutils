/- Shared copy operations. -/
import Lutils.Shared.Common
import Lutils.Shared.Path
import Lutils.Shared.Remove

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

/-- Create new files exclusively. On a collision, open without truncating and
check the handles we will actually use, including for recursive copies. -/
def copyFile (prog : String) (src dst : FilePath) (policy : CopyPolicy)
    (update : Bool := false) : IO UInt32 := do
  let input ← IO.FS.Handle.mk src .read
  let opened ← (IO.FS.Handle.mk dst .writeNew).toBaseIO
  let output ← match opened, policy with
    | .ok handle, _ => pure handle
    | .error (.alreadyExists ..), .noClobber => return exitOk
    | .error (.alreadyExists ..), _ =>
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
    | .error e, _ => throw e
  let mut reading := true
  while reading do
    let chunk ← input.read 65536
    if chunk.isEmpty then
      reading := false
    else
      output.write chunk
  output.flush
  return exitOk

@[extern "lu_readlink"] private opaque copyLinkBytes (path : @& String) : IO ByteArray
@[extern "lu_cp_symlink"] private opaque createCopyLink
    (target : @& ByteArray) (path : @& String) : IO Bool
@[extern "lu_mv_same_file"] private opaque sameLinkEntry
    (src dst : @& String) (followSource : Bool) : IO Bool

private def copySymlink (prog : String) (src dst : FilePath) (source : IO.FS.Metadata)
    (policy : CopyPolicy) (update : Bool) : IO UInt32 := do
  let target := (← copyLinkBytes src.toString).push 0
  if ← createCopyLink target dst.toString then return exitOk
  if policy == .noClobber then return exitOk
  let dest ← dst.symlinkMetadata
  -- Never replace the source entry or its regular-file referent.
  if ← sameLinkEntry src.toString dst.toString (dest.type != .symlink) then
    reportError prog s!"'{src}' and '{dst}' are the same file"
    return exitFail
  if update && compare source.modified dest.modified != .gt then return exitOk
  if !(← confirmIf (policy == .interactive) s!"{prog}: overwrite '{dst}'? ") then
    return exitFail
  -- Stage the replacement beside dst. Never unlink dst or write through it.
  let suffix := hexEncode (← IO.getRandomBytes 16)
  let tmp := dst.parent.getD "." / s!".lutils-cp-{suffix}"
  unless ← createCopyLink target tmp.toString do throw (IO.userError "File exists")
  try
    IO.FS.rename tmp dst
  catch e =>
    IO.FS.removeFile tmp
    throw e
  return exitOk

partial def copyRecursive (prog : String) (src dst : FilePath)
    (policy : CopyPolicy := .overwrite) (update : Bool := false)
    (links : CopyLinks := .reject) (recursive : Bool := true)
    (ancestors : List FilePath := []) : IO UInt32 := do
  let stat := if links == .follow then src.metadata else src.symlinkMetadata
  match ← stat.toBaseIO with
  | .error e =>
      reportError prog s!"cannot stat '{src}': {describeError e}"
      return exitFail
  | .ok md =>
      try
        if md.type == .symlink && links == .preserve then
          return ← copySymlink prog src dst md policy update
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
          -- The user's directory operand was handled by copyDest. A link at
          -- the computed entry must not redirect a recursive merge elsewhere.
          if links != .reject then
            if let .ok dest ← dst.symlinkMetadata.toBaseIO then
              if dest.type == .symlink then
                reportError prog s!"cannot overwrite non-directory '{dst}' with directory '{src}'"
                return exitFail
          IO.FS.createDirAll dst
          let mut status := exitOk
          for entry in ← src.readDir do
            let code ← copyRecursive prog entry.path (dst / entry.fileName)
              policy update links recursive parents
            if code != exitOk then status := exitFail
          return status
        else if md.type == .file then
          copyFile prog src dst policy update
        else
          reportError prog s!"cannot copy special file '{src}'"
          return exitFail
      catch e =>
        reportError prog s!"cannot copy '{src}' to '{dst}': {describeError e}"
        return exitFail

/-- Destination for copying `src`: into `dst` when it is a directory. -/
def copyDest (src dst : FilePath) : IO FilePath := do
  if ← dst.isDir then
    return dst / baseNameOf (toString src)
  else
    return dst

end Lutils
