/- Mv utility implementation. -/
import Lutils.Shared.Common
import Lutils.Shared.Copy
import Lutils.Shared.Destination
import Lutils.Shared.Remove
import Lutils.Shared.PathQuote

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

private def moveOne (prog : String) (src target : FilePath)
    (overwrite : MvOverwrite) (update verbose : Bool) : IO UInt32 := do
  let source ← match ← src.symlinkMetadata.toBaseIO with
    | .ok md => pure md
    | .error e =>
        reportError prog s!"cannot stat '{src}': {describeError e}"
        return exitFail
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
    if verbose then
      let unicode ← unicodeLocale
      IO.println s!"renamed {shellQuotePath src.toString unicode} -> {shellQuotePath target.toString unicode}"
    return exitOk
  catch e =>
    if overwrite == .skip then
      if let .alreadyExists .. := e then return exitOk
    else if let .unsupportedOperation 18 _ := e then
      -- EXDEV: the copy fallback opens its destination for overwriting.
      let code ← copyRecursive prog src target
      if code != exitOk then return exitFail
      if verbose then
        let unicode ← unicodeLocale
        IO.println s!"copied {shellQuotePath src.toString unicode} -> {shellQuotePath target.toString unicode}"
      return ← removeRecursive prog false false verbose src
    reportError prog s!"cannot move '{src}' to '{target}': {describeError e}"
    return exitFail

/-- `mv [-finuv] SOURCE... DEST`: `rename` with copy+remove fallback (EXDEV). -/
def runMv : Applet := fun prog args => do
  let opts ← match parseDestinationArgs args with
    | .ok opts => pure opts
    | .error message =>
        reportError prog message
        return exitFail
  if let some code ← handleMetaFlags prog "mv [OPTION]... SOURCE... DEST" opts.flags then
    return code
  let mut overwrite := MvOverwrite.replace
  let mut update := false
  let mut verbose := false
  for flag in opts.flags do
    match flag with
    | "-f" | "--force" => overwrite := .replace
    | "-i" | "--interactive" => overwrite := .ask
    | "-n" | "--no-clobber" => overwrite := .skip
    | "-u" | "--update" => update := true
    | "-v" | "--verbose" => verbose := true
    | _ =>
        reportError prog s!"invalid option -- '{flag}'"
        return exitFail
  opts.forSources prog fun src target =>
    moveOne prog src target overwrite update verbose

/-- Multicall registration for `mv`. -/
abbrev MvApplet := AppletTag "mv" runMv

end Lutils
