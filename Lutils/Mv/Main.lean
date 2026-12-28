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

private structure MoveResult where
  saved : Option FilePath
  copied : Option FileStat := none

private def verifyMoveSource (src : FilePath) (original : FileStat) : IO Unit := do
  let current ← FileStat.read (stripTrailingSlashes src.toString) false
  if current.device != original.device || current.inode != original.inode then
    throw (IO.userError "source changed during copy")

/-- A mount on the source name is not an entry we can remove after copying.
Reject it even if rename reported EXDEV before checking the source. -/
private def checkMoveRoot (source parent : FileStat) (trailing : Bool) : Except String Unit :=
  if source.device != parent.device then .error "Device or resource busy"
  else if trailing && FileStat.typeBits source.mode != FileStat.directoryType then
    .error "Not a directory"
  else .ok ()

#guard
  let dir : FileStat := ⟨1, 3, 0o040755, 2, 0, 0, 0, 0, 0, none⟩
  (checkMoveRoot dir dir true).toOption.isSome &&
    (checkMoveRoot { dir with device := 2 } dir false).toOption.isNone &&
    (checkMoveRoot { dir with mode := 0o120777 } dir true).toOption.isNone

private def checkedMoveSource (src : FilePath) : IO FileStat := do
  let bare : FilePath := stripTrailingSlashes src.toString
  let source ← FileStat.read bare.toString false
  let parent ← FileStat.read (bare.parent.getD ".").toString true
  IO.ofExcept (checkMoveRoot source parent (src.toString.endsWith '/'))
  return source

/-- Back up only when the replacement is ready, including after a staged copy. -/
private def publishMove (src target : FilePath) (backup : Backup) (exclusive : Bool)
    (replacement : FilePath) : IO (Option FilePath) := do
  let saved ← backup.moveAside src target
  try
    if exclusive then IO.FS.renameIfNew replacement target else IO.FS.rename replacement target
    return saved
  catch e =>
    Backup.restore saved target
    throw e

/-- Stage cross-device copies beside the target. Publication by rename replaces
a destination link itself, without writing through it or changing other links. -/
private def copyMove (prog : String) (src target : FilePath)
    (publish : FilePath → IO (Option FilePath)) : IO (Option MoveResult) := do
  if [".", "..", "/"].contains (baseNameOf src.toString) then
    throw (IO.userError "invalid source directory")
  let original ← checkedMoveSource src
  let suffix := hexEncode (← IO.getRandomBytes 16)
  let tmp := target.parent.getD "." / s!".lutils-mv-{suffix}"
  Filesystem.createDirMode tmp.toString 0o700 false
  try
    let staged := tmp / "entry"
    let hardLinks ← IO.mkRef ({} : CopyHardLinks)
    let attrs : CopyAttributes :=
      { mode := .preserve, owner := true, timestamps := true, hardLinks := some hardLinks }
    let code ← copyRecursive prog src staged (links := .preserve) (attrs := attrs)
    if code != exitOk then return none
    verifyMoveSource src original
    let saved ← publish staged
    return some { saved, copied := some original }
  finally
    discard <| removeRecursive prog true false false tmp

/-- A trailing slash follows a symlink during metadata lookup. Back up only the
entry that was checked, and avoid consuming a prior backup on a known EXDEV. -/
private def backupAcrossDevices (src target : FilePath) : IO Bool := do
  let source ← checkedMoveSource src
  let bare : FilePath := stripTrailingSlashes target.toString
  if target.toString.endsWith '/' then
    if (← bare.symlinkMetadata).type != .dir ||
        FileStat.typeBits source.mode != FileStat.directoryType then
      throw (IO.userError "Not a directory")
  let parent ← FileStat.read (bare.parent.getD ".").toString true
  return source.device != parent.device

private def installMove (prog : String) (src target : FilePath) (opts : MvOptions)
    (backup : Backup) (exclusive : Bool) : IO (Option MoveResult) := do
  let across ← if backup.enabled then backupAcrossDevices src target else pure false
  let target := if backup.enabled then FilePath.mk (stripTrailingSlashes target.toString) else target
  let publish := publishMove src target backup exclusive
  unless across do
    match ← (publish src).toBaseIO with
    | .ok saved => return some { saved }
    | .error (.unsupportedOperation 18 _) => pure () -- EXDEV
    | .error e => throw e
  if opts.noCopy then throw (IO.userError "Invalid cross-device link")
  copyMove prog src target publish

private def moveOne (prog : String) (opts : MvOptions) (backup : Backup)
    (src target : FilePath) : IO UInt32 := do
  let source ← match ← src.symlinkMetadata.toBaseIO with
    | .ok md => pure md
    | .error e =>
        reportError prog s!"cannot stat '{src}': {describeError e}"
        return exitFail
  try
    let mut pending := Backup.off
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
          pending := backup
    | .error (.noFileOrDirectory ..) => pure ()
    | .error e =>
        reportError prog s!"cannot stat '{target}': {describeError e}"
        return exitFail
    let exclusive := opts.update.keepExisting || backup.enabled
    let result ← match ← (installMove prog src target opts pending exclusive).toBaseIO with
      | .ok result => pure result
      | .error e =>
        if opts.update.keepExisting then
          if let .alreadyExists .. := e then return ← occupiedMove prog target opts.update
        throw e
    let some result := result | return exitFail
    if opts.verbose then
      let unicode ← unicodeLocale
      let action := if result.copied.isSome then "copied" else "renamed"
      let extra := match result.saved with
        | some path => s!" (backup: {shellQuotePath path.toString unicode})"
        | none => ""
      IO.println s!"{action} {shellQuotePath src.toString unicode} -> {shellQuotePath target.toString unicode}{extra}"
    if let some original := result.copied then
      verifyMoveSource src original
      return ← removeRecursive prog false false opts.verbose src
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
