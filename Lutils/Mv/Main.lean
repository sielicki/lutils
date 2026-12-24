/- Mv utility implementation. -/
import Lutils.Shared.Common
import Lutils.Shared.Copy
import Lutils.Shared.Remove

namespace Lutils

open System (FilePath)

private inductive MvOverwrite where
  | replace
  | ask
  | skip
  deriving BEq

@[extern "lu_mv_same_file"] private opaque sameMoveFile
    (src dst : @& String) (followSource : Bool) : IO Bool

private def moveConflict (src dst : FilePath) (source dest : IO.FS.Metadata) : IO Bool := do
  -- Rename replaces a destination symlink itself. In the other direction,
  -- moving a link over its own referent would destroy the referent.
  let follow := source.type == .symlink && dest.type != .symlink
  if !(← sameMoveFile src.toString dst.toString follow) then return false
  if follow && dest.numLinks > 1 then
    -- Replacing a different hard link still leaves the referent in place.
    return (← IO.FS.realPath src) == (← IO.FS.realPath dst)
  return true

private def moveOne (prog : String) (src dst : FilePath)
    (overwrite : MvOverwrite) (update : Bool) : IO UInt32 := do
  let source ← match ← src.symlinkMetadata.toBaseIO with
    | .ok md => pure md
    | .error e =>
        reportError prog s!"cannot stat '{src}': {describeError e}"
        return exitFail
  let target ← copyDest src dst
  try
    -- A dangling symlink still occupies the destination name.
    match ← target.symlinkMetadata.toBaseIO with
    | .ok dest =>
        if overwrite == .skip then return exitOk
        if ← moveConflict src target source dest then
          reportError prog s!"'{src}' and '{target}' are the same file"
          return exitFail
        if update && compare source.modified dest.modified != .gt then return exitOk
        if !(← confirmIf (overwrite == .ask) s!"{prog}: overwrite '{target}'? ") then
          return exitFail
    | .error (.noFileOrDirectory ..) => pure ()
    | .error e =>
        reportError prog s!"cannot stat '{target}': {describeError e}"
        return exitFail
  catch e =>
    reportError prog s!"cannot move '{src}' to '{target}': {describeError e}"
    return exitFail
  try
    -- A new entry may have appeared since the metadata lookup.
    if overwrite == .skip then IO.FS.renameIfNew src target
    else IO.FS.rename src target
    return exitOk
  catch e =>
    if overwrite == .skip then
      if let .alreadyExists .. := e then return exitOk
    else if let .unsupportedOperation 18 _ := e then
      -- EXDEV: the copy fallback opens its destination for overwriting.
      let code ← copyRecursive prog src target
      if code != exitOk then return exitFail
      return ← removeRecursive prog false false false src
    reportError prog s!"cannot move '{src}' to '{target}': {describeError e}"
    return exitFail

/-- `mv [-finu] SOURCE... DEST`: `rename` with copy+remove fallback (EXDEV). -/
def runMv : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "mv [OPTION]... SOURCE... DEST" args then
    return code
  let (before, positional) := splitDoubleDash args
  let mut overwrite := MvOverwrite.replace
  let mut update := false
  let mut filesRev : List String := []
  for a in before do
    if a == "-" then
      filesRev := a :: filesRev
    else if a.startsWith "--" then
      match a with
      | "--force" => overwrite := .replace
      | "--interactive" => overwrite := .ask
      | "--no-clobber" => overwrite := .skip
      | "--update" => update := true
      | "--verbose" => pure ()
      | _ =>
          reportError prog s!"invalid option -- '{a}'"
          return exitFail
    else if a.startsWith "-" && a.length > 1 then
      for c in a.toList.drop 1 do
        match c with
        | 'f' => overwrite := .replace
        | 'i' => overwrite := .ask
        | 'n' => overwrite := .skip
        | 'u' => update := true
        | 'v' => pure ()
        | _ =>
            reportError prog s!"invalid option -- '{c}'"
            return exitFail
    else
      filesRev := a :: filesRev
  let files := filesRev.reverse ++ positional
  match files.reverse with
  | [] =>
      reportError prog "missing file operand"
      IO.eprintln s!"Usage: mv [OPTION]... SOURCE... DEST"
      return exitFail
  | [src] =>
      reportError prog s!"missing destination file operand after '{src}'"
      return exitFail
  | dst :: reversedSources =>
      let srcs := reversedSources.reverse
      let dstPath : FilePath := dst
      let dstIsDir ← dstPath.isDir
      if srcs.length > 1 && !dstIsDir then
        reportError prog s!"target '{dst}' is not a directory"
        return exitFail
      let mut status := exitOk
      for src in srcs do
        let code ← moveOne prog src dstPath overwrite update
        if code != exitOk then status := exitFail
      return status

/-- Multicall registration for `mv`. -/
abbrev MvApplet := AppletTag "mv" runMv

end Lutils
