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

/-- Detect copies that would overwrite a source or recurse into it. -/
def copyConflict? (src dst : FilePath) (kind : IO.FS.FileType) :
    IO (Option CopyConflict) := do
  let source ← IO.FS.realPath src
  let target ← prospectiveRealPath dst
  return classifyCopyTarget source target kind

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

partial def copyRecursive (prog : String) (src dst : FilePath)
    (policy : CopyPolicy := .overwrite) (update : Bool := false) : IO UInt32 := do
  match ← src.symlinkMetadata.toBaseIO with
  | .error e =>
      reportError prog s!"cannot stat '{src}': {describeError e}"
      return exitFail
  | .ok md =>
      try
        if md.type == .dir then
          IO.FS.createDirAll dst
          let mut status := exitOk
          for entry in ← src.readDir do
            let code ← copyRecursive prog entry.path (dst / entry.fileName) policy update
            if code != exitOk then status := exitFail
          return status
        else if md.type == .file then
          copyFile prog src dst policy update
        else
          reportError prog s!"cannot copy special file '{src}' yet (needs FFI for symlinks/devices)"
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
