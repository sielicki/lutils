-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Link
import Lutils.Shared.PathQuote
import Lutils.Shared.Backup
import Lutils.Realpath.Main

namespace Lutils

open System (FilePath)

@[extern "lu_symlink"] private opaque makeSymlink (target path : @& String) : IO Unit
@[extern "lu_mv_same_file"] private opaque sameLnEntry
    (src dst : @& String) (followSource : Bool) : IO Bool

private structure LnOptions where
  symbolic : Bool := false
  relative : Bool := false
  force : Bool := false
  noDereference : Bool := false
  logical : Bool := false
  verbose : Bool := false
  backup : Backup := .off

private def sameLnName (src dst : FilePath) : IO Bool := do
  if baseNameOf src.toString != baseNameOf dst.toString then return false
  return (← IO.FS.realPath (src.parent.getD ".")) == (← IO.FS.realPath (dst.parent.getD "."))

/-- Stage forced replacements beside the destination. A missing hard-link
source or an unsuccessful rename must leave the original entry in place. -/
private def createLnEntry (opts : LnOptions) (original src dst : FilePath) :
    IO (Option FilePath) := do
  let create := fun (path : FilePath) =>
    if opts.symbolic then makeSymlink src.toString path.toString
    else IO.FS.hardLink src path
  if !opts.force && !opts.backup.enabled then
    create dst
    return none
  match ← dst.symlinkMetadata.toBaseIO with
  | .error (.noFileOrDirectory ..) =>
      create dst
      return none
  | .error e => throw e
  | .ok old =>
      if old.type == .dir then throw (IO.userError "Is a directory")
      -- A relative symlink's text is interpreted from the destination parent.
      let ref := if opts.symbolic && !src.isAbsolute then dst.parent.getD "." / src else src
      if opts.backup.enabled then
        -- Distinct hard links to the same inode can be backed up separately.
        unless opts.symbolic do
          if ← sameLnName src dst then
            throw (IO.userError "source and destination are the same file")
      else
        if opts.symbolic && !opts.relative && ref != src then
          if ← sameLnEntry src.toString dst.toString true then
            throw (IO.userError "source and destination are the same file")
        if ← sameLnEntry ref.toString dst.toString opts.symbolic then
          throw (IO.userError "source and destination are the same file")
      let suffix := hexEncode (← IO.getRandomBytes 16)
      let tmp := dst.parent.getD "." / s!".lutils-ln-{suffix}"
      create tmp
      try
        -- -L and -sr transform the link target. Also protect the operand itself.
        let saved ← opts.backup.moveAside original dst (if opts.symbolic then some ref else none)
        try
          if opts.backup.enabled then IO.FS.renameIfNew tmp dst
          else IO.FS.rename tmp dst
        catch e =>
          Backup.restore saved dst
          throw e
        return saved
      catch e =>
        IO.FS.removeFile tmp
        throw e

private def linkOne (prog : String) (opts : LnOptions) (src dst : FilePath) : IO UInt32 := do
  try
    let mut target := src
    if opts.relative then
      let dir ← IO.FS.realPath (dst.parent.getD ".")
      target := relativePathFrom dir.toString (← prospectiveRealPath src).toString
    else if !opts.symbolic && (opts.logical || opts.backup.enabled) then
      let lookup := if opts.logical then IO.FS.realPath src else src.symlinkMetadata *> pure src
      match ← lookup.toBaseIO with
      | .ok path => target := path
      | .error e =>
          let source := shellQuotePath src.toString (← unicodeLocale)
          reportError prog s!"failed to access {source}: {describeError e}"
          return exitFail
    let saved ← createLnEntry opts src target dst
    if opts.verbose then
      let arrow := if opts.symbolic then "->" else "=>"
      let display := if opts.relative then target else src
      let unicode ← unicodeLocale
      let backup := match saved with
        | none => ""
        | some path => shellQuotePath path.toString unicode ++ " ~ "
      let dest := shellQuotePath dst.toString unicode
      IO.println s!"{backup}{dest} {arrow} {shellQuotePath display.toString unicode}"
    return exitOk
  catch e =>
    reportFileError prog dst.toString e
    return exitFail

def runLn : Applet := fun prog args => do
  let (operands, backupOptions) ← match parseBackupDestinationArgs args with
    | .ok parsed => pure parsed
    | .error message => return ← linkUsageError prog message
  let usage := "ln [OPTION]... TARGET... [LINK_NAME | DIRECTORY]"
  if let some code ← handleMetaFlags prog usage operands.flags then return code
  let mut opts : LnOptions := {}
  for flag in operands.flags do
    match flag with
    | "-s" | "--symbolic" => opts := { opts with symbolic := true }
    | "-r" | "--relative" => opts := { opts with relative := true }
    | "-f" | "--force" => opts := { opts with force := true }
    | "-n" | "--no-dereference" => opts := { opts with noDereference := true }
    | "-L" | "--logical" => opts := { opts with logical := true }
    | "-P" | "--physical" => opts := { opts with logical := false }
    | "-v" | "--verbose" => opts := { opts with verbose := true }
    | _ => return ← linkUsageError prog s!"unrecognized option '{flag}'"
  if opts.relative && !opts.symbolic then
    reportError prog "cannot do --relative without --symbolic"
    return exitFail
  match ← backupOptions.resolve.toBaseIO with
  | .ok backup => opts := { opts with backup }
  | .error e =>
      reportError prog (describeError e)
      return exitFail
  let mut plan := operands
  if plan.targetDir.isNone then
    match plan.files with
    | [source] =>
        if plan.exactName then
          return ← linkUsageError prog s!"missing destination file operand after {← linkQuote source}"
        plan := { plan with targetDir := some "." }
    | _ =>
        if opts.noDereference then
          if let some raw := plan.files.getLast? then
            let dst : FilePath := raw
            if let .ok md ← dst.symlinkMetadata.toBaseIO then
              if md.type == .symlink then plan := { plan with exactName := true }
  plan.forSources prog (linkOne prog opts)

/-- Standalone entry point for `ln`. -/
abbrev LnApplet := AppletTag "ln" runLn

end Lutils
