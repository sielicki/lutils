-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Destination

namespace Lutils

open System (FilePath)

structure BackupOptions where
  enabled : Bool := false
  control : Option String := none
  suffix : Option String := none

/-- Keep the last explicit control and suffix even when followed by a bare -b. -/
def parseBackupDestinationArgs (args : List String) :
    Except String (DestinationArgs × BackupOptions) := do
  let dest ← parseDestinationArgsWithSuffix args
  let mut opts : BackupOptions := {}
  let mut flags := []
  for flag in dest.flags do
    if flag == "-b" || flag == "--backup" then
      opts := { opts with enabled := true }
    else if flag.startsWith "--backup=" then
      opts := { opts with enabled := true, control := some (flag.drop "--backup=".length).copy }
    else if flag.startsWith "--suffix=" then
      opts := { opts with enabled := true, suffix := some (flag.drop "--suffix=".length).copy }
    else flags := flag :: flags
  return ({ dest with flags := flags.reverse }, opts)

inductive Backup where
  | off
  | simple (suffix : String)
  | existing (suffix : String)
  | numbered
  deriving BEq

def Backup.enabled : Backup → Bool
  | .off => false
  | _ => true

private def backupPolicy (control suffix : String) : Except String Backup :=
  match control with
  | "none" | "off" => .ok .off
  | "numbered" | "t" => .ok .numbered
  | "" | "existing" | "nil" => .ok (.existing suffix)
  | "simple" | "never" => .ok (.simple suffix)
  | _ => .error s!"invalid backup type '{control}'"

def BackupOptions.resolve (opts : BackupOptions) : IO Backup := do
  unless opts.enabled do return .off
  let control ← match opts.control with
    | some value => pure value
    | none => pure ((← IO.getEnv "VERSION_CONTROL").getD "")
  let suffix ← match opts.suffix with
    | some value => pure value
    | none => pure ((← IO.getEnv "SIMPLE_BACKUP_SUFFIX").getD "~")
  IO.ofExcept (backupPolicy control suffix)

namespace Backup

/-- Only canonical positive versions of this exact basename participate. -/
private def version (base name : String) : Nat := Id.run do
  let start := base ++ ".~"
  unless name.startsWith start && name.endsWith '~' do return 0
  let digits := ((name.drop start.length).dropEnd 1).copy
  if digits.startsWith '0' then return 0
  return digits.toNat?.getD 0

private def simplePath (target : FilePath) (suffix : String) : FilePath :=
  let suffix := if suffix.isEmpty || suffix.contains '/' then "~" else suffix
  FilePath.mk (target.toString ++ suffix)

/-- Pick one past the largest existing version, even if there are gaps. -/
private def numberedPath (target : FilePath) (fallback : Option String) : IO (FilePath × Bool) := do
  let entries ← (target.parent.getD ".").readDir
  let base := baseNameOf target.toString
  let last := entries.foldl (fun n entry => max n (version base entry.fileName)) 0
  if let some suffix := fallback then
    if last == 0 then return (simplePath target suffix, false)
  return (FilePath.mk s!"{target}.~{last + 1}~", true)

@[extern "lu_mv_same_file"] private opaque sameEntry
    (src dst : @& String) (followSource : Bool) : IO Bool

/-- A symbolic link can refer to a missing file. Protect both the named
entry and its referent when the backup would replace either one. -/
private def aliases (source path : FilePath) : IO Bool := do
  if ← sameEntry source.toString path.toString true then return true
  if let .ok metadata ← source.symlinkMetadata.toBaseIO then
    if metadata.type == .symlink then return ← sameEntry source.toString path.toString false
  return false

/-- Rename the existing entry itself, including dangling symlinks. Never
replace a numbered backup or overwrite a source through a directory alias. -/
def moveAside (backup : Backup) (src dst : FilePath) (linkTarget : Option FilePath := none) :
    IO (Option FilePath) := do
  unless backup.enabled do return none
  match ← dst.symlinkMetadata.toBaseIO with
  | .error (.noFileOrDirectory ..) => return none
  | .error e => throw e
  | .ok _ => pure ()
  let target : FilePath := stripTrailingSlashes dst.toString
  let (path, isNumbered) ← match backup with
    | .off => return none
    | .simple suffix => pure (simplePath target suffix, false)
    | .existing suffix => numberedPath target (some suffix)
    | .numbered => numberedPath target none
  if isNumbered then
    IO.FS.renameIfNew target path
  else
    match ← path.symlinkMetadata.toBaseIO with
    | .error (.noFileOrDirectory ..) => IO.FS.renameIfNew target path
    | .error e => throw e
    | .ok _ =>
        if ← aliases src path then
          throw (IO.userError s!"backup '{path}' would overwrite source '{src}'")
        if let some ref := linkTarget then
          if ref != src && (← aliases ref path) then
            throw (IO.userError s!"backup '{path}' would overwrite link target '{ref}'")
        -- A rename between hard links to the same inode is a no-op.
        if ← sameEntry target.toString path.toString false then IO.FS.removeFile target
        else IO.FS.rename target path
  return some path

/-- A concurrent creation at the original name must survive a failed operation. -/
def restore (saved : Option FilePath) (dst : FilePath) : IO Unit := do
  if let some path := saved then IO.FS.renameIfNew path dst

#guard version "a" "a.~13~" == 13
#guard version "a" "a.~09~" == 0
#guard version "a" "aa.~3~" == 0
#guard (simplePath "a" "").toString == "a~"
#guard (simplePath "a" "../b").toString == "a~"
#guard (backupPolicy "nil" ".bak").toOption == some (.existing ".bak")
#guard (backupPolicy "off" "~").toOption == some .off
#guard (parseBackupDestinationArgs ["--backup=t", "-fbS.tmp", "-t", "dir", "--", "-b"]).toOption.any
  fun (d, b) => d.flags == ["-f"] && d.targetDir == some "dir" && d.files == ["-b"] &&
    b.enabled && b.control == some "t" && b.suffix == some ".tmp"
#guard (parseBackupDestinationArgs ["--suffix", "-t", "src", "dst"]).toOption.any
  fun (d, b) => d.targetDir.isNone && d.files == ["src", "dst"] && b.suffix == some "-t"
#guard (parseBackupDestinationArgs ["-S"]).toOption.isNone

end Backup
end Lutils
