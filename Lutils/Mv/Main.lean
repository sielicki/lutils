-- SPDX-License-Identifier: Apache-2.0
/- Mv utility implementation. -/
import Lutils.Shared.Backup
import Lutils.Shared.Common
import Lutils.Shared.Copy
import Lutils.Shared.Destination
import Lutils.Shared.Remove
import Lutils.Shared.PathQuote

namespace Lutils

open System (FilePath)

private inductive MvOverwrite where
  | replace | ask | skip
  deriving BEq

private inductive MvUpdate where
  | all | older | skip | reject
  deriving BEq

private def MvUpdate.keepExisting (policy : MvUpdate) : Bool :=
  policy == .skip || policy == .reject

private structure MvOptions where
  overwrite : MvOverwrite := .replace
  update : MvUpdate := .all
  noCopy : Bool := false
  verbose : Bool := false

/-- The last of -f, -i and -n wins independently of the last update option.
An effective -n always prohibits replacement. -/
private def mvOptions (flags : List String) : Except String MvOptions := do
  let mut opts : MvOptions := {}
  for flag in flags do
    match flag with
    | "-f" | "--force" => opts := { opts with overwrite := .replace }
    | "-i" | "--interactive" => opts := { opts with overwrite := .ask }
    | "-n" | "--no-clobber" => opts := { opts with overwrite := .skip }
    | "-u" | "--update" | "--update=older" => opts := { opts with update := .older }
    | "--update=all" => opts := { opts with update := .all }
    | "--update=none" => opts := { opts with update := .skip }
    | "--update=none-fail" => opts := { opts with update := .reject }
    | "--no-copy" => opts := { opts with noCopy := true }
    | "-v" | "--verbose" => opts := { opts with verbose := true }
    | _ => throw s!"invalid option -- '{flag}'"
  return if opts.overwrite == .skip then { opts with update := .skip } else opts

#guard ((mvOptions ["-n", "--update=all"]).toOption.map (·.update)) == some .skip
#guard ((mvOptions ["-n", "-u", "-f"]).toOption.map (·.update)) == some .older
#guard ((mvOptions ["--update=none", "-f"]).toOption.map (·.update)) == some .skip
#guard (mvOptions ["--update=invalid"]).toOption.isNone

@[extern "lu_mv_same_file"] private opaque sameMoveFile
    (src dst : @& String) (followSource : Bool) : IO Bool

private def moveConflict (src dst : FilePath) (source dest : IO.FS.Metadata)
    (backup : Bool) : IO Bool := do
  -- Without a backup, moving a link over its own referent would destroy it.
  let follow := !backup && source.type == .symlink && dest.type != .symlink
  if !(← sameMoveFile src.toString dst.toString follow) then return false
  if backup && dest.numLinks > 1 && dest.type != .dir then
    -- A backup can preserve distinct hard links, but never rename the source itself.
    if src.fileName != dst.fileName then return false
    return (← IO.FS.realPath (src.parent.getD ".")) == (← IO.FS.realPath (dst.parent.getD "."))
  if follow && dest.numLinks > 1 then
    return (← IO.FS.realPath src) == (← IO.FS.realPath dst)
  return true

private def occupiedMove (prog : String) (target : FilePath) (update : MvUpdate) : IO UInt32 := do
  if update == .reject then
    reportError prog s!"not replacing {shellQuotePath target.toString (← unicodeLocale)}"
    return exitFail
  return exitOk

/-- Never copy through a path that was checked for absence. Publish the completed
copy exclusively, leaving the source intact if another entry appeared meanwhile. -/
private def copyMoveIfNew (prog : String) (src target : FilePath) : IO UInt32 := do
  let suffix := hexEncode (← IO.getRandomBytes 16)
  let tmp := target.parent.getD "." / s!".lutils-mv-{suffix}"
  Filesystem.createDirMode tmp.toString 0o700 false
  try
    let staged := tmp / "entry"
    let code ← copyRecursive prog src staged (links := .preserve)
      (attrs := { mode := .preserve, owner := true, timestamps := true })
    if code == exitOk then IO.FS.renameIfNew staged target
    return code
  finally
    discard <| removeRecursive prog true false false tmp

private inductive MoveResult where
  | renamed | copied | failed
  deriving BEq

private def installMove (prog : String) (src target : FilePath) (opts : MvOptions)
    (exclusive : Bool) : IO MoveResult := do
  try
    if exclusive then IO.FS.renameIfNew src target else IO.FS.rename src target
    return .renamed
  catch e =>
    if opts.noCopy then throw e
    -- EXDEV is the only rename error for which copying is appropriate.
    let .unsupportedOperation 18 _ := e | throw e
    let code ← if exclusive then copyMoveIfNew prog src target
      else copyRecursive prog src target (attrs := { verbose := opts.verbose })
    return if code == exitOk then .copied else .failed

/-- A trailing slash follows a symlink during metadata lookup. Back up only the
entry that was checked, and avoid consuming a prior backup on a known EXDEV. -/
private def checkMoveBackup (src target : FilePath) (noCopy : Bool) : IO Unit := do
  for path in [src, target] do
    if path.toString.endsWith '/' then
      let bare : FilePath := stripTrailingSlashes path.toString
      if (← bare.symlinkMetadata).type != .dir then throw (IO.userError "Not a directory")
  if target.toString.endsWith '/' then
    if (← src.symlinkMetadata).type != .dir then throw (IO.userError "Not a directory")
  if noCopy then
    let source ← FileStat.read src.toString false
    let parent ← FileStat.read (target.parent.getD ".").toString true
    if source.device != parent.device then throw (IO.userError "Invalid cross-device link")

private def moveOne (prog : String) (opts : MvOptions) (backup : Backup)
    (src target : FilePath) : IO UInt32 := do
  let source ← match ← src.symlinkMetadata.toBaseIO with
    | .ok md => pure md
    | .error e =>
        reportError prog s!"cannot stat '{src}': {describeError e}"
        return exitFail
  try
    let mut saved : Option FilePath := none
    -- A dangling symlink still occupies the destination name.
    match ← target.symlinkMetadata.toBaseIO with
    | .ok dest =>
        if opts.update.keepExisting then return ← occupiedMove prog target opts.update
        if ← moveConflict src target source dest backup.enabled then
          reportError prog s!"'{src}' and '{target}' are the same file"
          return exitFail
        if opts.update == .older && source.type != .dir &&
            compare source.modified dest.modified != .gt then return exitOk
        if !(← confirmIf (opts.overwrite == .ask) s!"{prog}: overwrite '{target}'? ") then
          return exitFail
        if backup.enabled && ![".", ".."].contains (baseNameOf src.toString) then
          checkMoveBackup src target opts.noCopy
          saved ← backup.moveAside src target
    | .error (.noFileOrDirectory ..) => pure ()
    | .error e =>
        reportError prog s!"cannot stat '{target}': {describeError e}"
        return exitFail
    let target := if saved.isSome then FilePath.mk (stripTrailingSlashes target.toString) else target
    let exclusive := opts.update.keepExisting || backup.enabled
    let result ← match ← (installMove prog src target opts exclusive).toBaseIO with
      | .ok result => pure result
      | .error e =>
        Backup.restore saved target
        if opts.update.keepExisting then
          if let .alreadyExists .. := e then return ← occupiedMove prog target opts.update
        throw e
    if result == .failed then
      Backup.restore saved target
      return exitFail
    if opts.verbose && (result == .renamed || exclusive) then
      let unicode ← unicodeLocale
      let action := if result == .renamed then "renamed" else "copied"
      let extra := match saved with
        | some path => s!" (backup: {shellQuotePath path.toString unicode})"
        | none => ""
      IO.println s!"{action} {shellQuotePath src.toString unicode} -> {shellQuotePath target.toString unicode}{extra}"
    if result == .copied then return ← removeRecursive prog false false opts.verbose src
    return exitOk
  catch e =>
    reportError prog s!"cannot move '{src}' to '{target}': {describeError e}"
    return exitFail

/-- Move entries by rename, with an optional cross-device copy fallback. -/
def runMv : Applet := fun prog args => do
  try
    let (operands, backups) ← IO.ofExcept (parseBackupDestinationArgs args)
    if let some code ← handleMetaFlags prog "mv [OPTION]... SOURCE... DEST" operands.flags then
      return code
    let opts ← IO.ofExcept (mvOptions operands.flags)
    if backups.enabled && opts.update.keepExisting then
      reportError prog "cannot combine --backup with --exchange, -n, or --update=none-fail"
      IO.eprintln s!"Try '{prog} --help' for more information."
      return exitFail
    let backup ← backups.resolve
    operands.forSources prog (moveOne prog opts backup)
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `mv`. -/
abbrev MvApplet := AppletTag "mv" runMv

end Lutils
