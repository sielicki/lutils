-- SPDX-License-Identifier: Apache-2.0
/- Shared copy operations. -/
import Lutils.Shared.Backup
import Lutils.Shared.Common
import Lutils.Shared.CopyFile
import Lutils.Shared.CopyXattr
import Lutils.Shared.Filesystem
import Lutils.Shared.Path
import Lutils.Shared.PathQuote
import Lutils.Shared.Remove
import Lutils.Shared.ProofGuard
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

/-- Reject aliases before checking freshness, even with -u or -i. -/
private def inspectCopyTarget (src dst : CopyFile.Stat) (update : Bool) : CopyTarget :=
  if src.device == dst.device && src.inode == dst.inode then .sameFile
  else if update && (src.modified < dst.modified ||
      (src.modified == dst.modified && src.modifiedNs <= dst.modifiedNs)) then .current
  else if dst.regular then .regular
  else .other

private theorem inspectCopyTarget_alias (src dst : CopyFile.Stat) (update : Bool)
    (device : src.device = dst.device) (inode : src.inode = dst.inode) :
    inspectCopyTarget src dst update = .sameFile := by
  simp [inspectCopyTarget, device, inode]

#guard (let src : CopyFile.Stat := ⟨1, 2, 1, 0o644, 0, 0, 0, 0, -1, 500, true, false⟩
        let dst := { src with inode := 3 }
        inspectCopyTarget src dst true == .current &&
          inspectCopyTarget src { dst with modifiedNs := 499 } true == .regular &&
          inspectCopyTarget src { dst with modified := 0, modifiedNs := 0 } true == .current)

inductive CopyMode where
  | masked -- Source permissions filtered by umask.
  | preserve
  | defaults -- --no-preserve=mode uses ordinary creation permissions.
  deriving BEq, Inhabited

/-- Preservation bypasses umask, but set-ID bits require matching user and group. -/
def CopyMode.permissions (mode : CopyMode) (source mask : Nat) (directory sameOwner : Bool) : Nat :=
  let bits := match mode with
    | .preserve => source &&& 0o7777
    | .masked => source &&& 0o777 &&& (0o777 ^^^ mask)
    | .defaults => (if directory then 0o777 else 0o666) &&& (0o777 ^^^ mask)
  if sameOwner then bits else bits &&& 0o1777

theorem CopyMode.permissions_changed_owner (mode : CopyMode) (source mask : Nat)
    (directory : Bool) :
    (mode.permissions source mask directory false).testBit 11 = false ∧
    (mode.permissions source mask directory false).testBit 10 = false := by
  have uid : (0o1777 : Nat).testBit 11 = false := by decide
  have gid : (0o1777 : Nat).testBit 10 = false := by decide
  simp [CopyMode.permissions, uid, gid]

#guard_proofs CopyMode.permissions_changed_owner

#guard CopyMode.permissions .preserve 0o7755 0o077 false false == 0o1755
#guard CopyMode.permissions .masked 0o7755 0o077 false true == 0o700
#guard CopyMode.permissions .defaults 0o700 0o022 false true == 0o644
#guard CopyMode.permissions .defaults 0o700 0o022 true true == 0o755

/-- The hard-link table spans all operands in a single cp invocation. -/
abbrev CopyHardLinks := Std.HashMap String (FilePath × CopyFile.Stat)

structure CopyAttributes where
  mode : CopyMode := .masked
  linkSource : Bool := false
  owner : Bool := false
  timestamps : Bool := false
  xattrs : CopyXattrs := .skip
  hardLinks : Option (IO.Ref CopyHardLinks) := none
  cloneAuto : Bool := false
  verbose : Bool := false
  force : Bool := false
  removeDestination : Bool := false
  backup : Backup := .off

private def CopyAttributes.replaceEntry (attrs : CopyAttributes) : Bool :=
  attrs.removeDestination || attrs.backup.enabled

private def sameCopyOwner (src dst : CopyFile.Stat) : Bool :=
  src.uid == dst.uid && src.gid == dst.gid

private def applyCopyMode (src dst : CopyFile.Stat) (fd : UInt32) (mode : CopyMode) : IO Unit := do
  let mask ← if mode == .preserve then pure 0 else Filesystem.currentMask
  let bits := mode.permissions src.mode mask.toNat dst.directory (sameCopyOwner src dst)
  CopyFile.setMode fd bits.toUInt32

private def finishCopy (prog : String) (dest : FilePath) (src : CopyFile.Stat)
    (input fd : UInt32) (created : Bool) (attrs : CopyAttributes) : IO CopyFile.Stat := do
  let mut dst ← CopyFile.stat fd
  unless dst.regular || dst.directory do return dst
  attrs.xattrs.copy prog dest.toString input fd
  if attrs.owner && !sameCopyOwner src dst then
    src.applyOwner (.inl fd)
    -- An unprivileged chown may leave the old owner in place.
    dst ← CopyFile.stat fd
  if created || attrs.mode == .preserve then
    -- Replace inherited or stale ACLs before chmod adjusts the group mask.
    -- Apply the final set-ID policy after both chown and the access ACL.
    if attrs.mode == .preserve then CopyXattrs.copyAcls input fd dst.directory
    applyCopyMode src dst fd attrs.mode
  if attrs.timestamps then src.applyTimes (.inl fd)
  return dst

@[extern "lu_cp_symlink"] private opaque createCopyLink
    (target : @& ByteArray) (path : @& String) : IO Bool
@[extern "lu_mv_same_file"] private opaque sameLinkEntry
    (src dst : @& String) (followSource : Bool) : IO Bool

private def reportCopy (prog : String) (src dst : FilePath) (dir : Bool := false)
    (saved : Option FilePath := none) (removed : Bool := false) : IO Unit := do
  let unicode ← unicodeLocale
  let target := shellQuotePath dst.toString unicode
  if prog == "mv" && dir then
    IO.println s!"created directory {target}"
  else
    if removed then IO.println s!"removed {target}"
    let action := if prog == "mv" then "copied " else ""
    let suffix := match saved with
      | none => ""
      | some path => s!" (backup: {shellQuotePath path.toString unicode})"
    IO.println s!"{action}{shellQuotePath src.toString unicode} -> {target}{suffix}"

private def sameIdentity (a b : CopyFile.Stat) : Bool :=
  a.device == b.device && a.inode == b.inode

private def checkEntry (path : FilePath) (expected : CopyFile.Stat)
    (follow : Bool := false) : IO Unit := do
  unless sameIdentity expected (← CopyFile.statPath path.toString follow) do
    throw (IO.userError s!"'{path}' changed during copy")

private def discardEntry (path : FilePath) (expected : CopyFile.Stat) : IO Unit := do
  if let .ok found ← (CopyFile.statPath path.toString false).toBaseIO then
    if sameIdentity expected found then IO.FS.removeFile path

private abbrev CreateEntry := FilePath → IO (Option CopyFile.Stat)

/-- Stage a complete replacement before moving the old entry. Refuse a
destination swap during an interactive prompt or while writing the copy. -/
private def replaceCopyEntry (src dst : FilePath) (source expected : CopyFile.Stat)
    (backup : Backup) (create : CreateEntry) : IO (Option FilePath × CopyFile.Stat) := do
  if expected.directory then throw (IO.userError "Is a directory")
  checkEntry src source source.regular
  checkEntry dst expected
  let suffix := hexEncode (← IO.getRandomBytes 16)
  let tmp := dst.parent.getD "." / s!".lutils-cp-{suffix}"
  let some staged ← create tmp | throw (IO.userError "File exists")
  try
    checkEntry src source source.regular
    checkEntry dst expected
    checkEntry tmp staged
    let saved ← backup.moveAside src dst
    if backup.enabled then
      if saved.isNone then throw (IO.userError "destination changed during copy")
      try
        checkEntry tmp staged
        IO.FS.renameIfNew tmp dst
      catch e =>
        Backup.restore saved dst
        throw e
    else IO.FS.rename tmp dst
    return (saved, staged)
  catch e =>
    discardEntry tmp staged
    throw e

private def copyLinkEntry (prog : String) (src dst : FilePath) (source : IO.FS.Metadata)
    (policy : CopyPolicy) (update : Bool) (attrs : CopyAttributes)
    (create : CreateEntry) : IO UInt32 := do
  let original ← CopyFile.statPath src.toString (source.type == .file)
  if (← create dst).isSome then
    if attrs.verbose then reportCopy prog src dst
    return exitOk
  if policy == .noClobber then return exitOk
  let dest ← dst.symlinkMetadata
  -- Never replace the source entry or its regular-file referent.
  if (← sameLinkEntry src.toString dst.toString false) ||
      (← sameLinkEntry src.toString dst.toString true) then
    reportError prog s!"'{src}' and '{dst}' are the same file"
    return exitFail
  if update && compare source.modified dest.modified != .gt then return exitOk
  let expected ← CopyFile.statPath dst.toString false
  if !(← confirmIf (policy == .interactive) s!"{prog}: overwrite '{dst}'? ") then
    return exitFail
  let (saved, _) ← replaceCopyEntry src dst original expected attrs.backup create
  if attrs.verbose then reportCopy prog src dst false saved
  return exitOk

/-- Archive aliases link to a prior destination. Only -l links to the source. -/
private def linkToPrior (prior : FilePath) (expected : CopyFile.Stat) (dst : FilePath) :
    IO (Option CopyFile.Stat) := do
  checkEntry prior expected
  try
    IO.FS.hardLink prior dst
  catch e =>
    if let .alreadyExists .. := e then
      return if ← sameLinkEntry prior.toString dst.toString false then some expected else none
    throw e
  checkEntry dst expected
  return some expected

/-- Distinct names in the same directory can be hard links. Compare the
parent directories too, so a directory symlink cannot disguise a self-copy. -/
private def sameCopyName (src dst : FilePath) : IO Bool := do
  if baseNameOf src.toString != baseNameOf dst.toString then return false
  let a ← CopyFile.statPath (src.parent.getD ".").toString true
  let b ← CopyFile.statPath (dst.parent.getD ".").toString true
  return sameIdentity a b

/-- Only explicit entry replacement may split a hard link. Never remove the
source name itself or its referent when the source was a symbolic link. -/
private def canReplace (replace sameName sameFile sourceLink : Bool) (links : Nat) : Bool :=
  !sameName && (!sameFile || (replace && !sourceLink && links > 1))

private theorem canReplace_preserves_source (replace sameName sameFile sourceLink : Bool)
    (links : Nat) (h : canReplace replace sameName sameFile sourceLink links = true) :
    sameName = false ∧ (sameFile = true → replace = true ∧ sourceLink = false ∧ links > 1) := by
  cases sameFile
  · simpa [canReplace] using h
  · simpa [canReplace, and_assoc] using h

#guard canReplace true false true false 2
#guard !canReplace false false true false 2
#guard !canReplace true true true false 2
#guard !canReplace true false true true 2

private def writeCopy (prog : String) (dst : FilePath) (attrs : CopyAttributes)
    (source : CopyFile.Stat) (input output : UInt32) (created : Bool) : IO CopyFile.Stat := do
  let cloned ← if attrs.cloneAuto && created then CopyFile.tryClone input output else pure false
  unless cloned do CopyFile.transfer input output
  finishCopy prog dst source input output created attrs

private inductive CopyResult where
  | stop (code : UInt32)
  | copied (target : CopyFile.Stat) (backup : Option FilePath) (removed : Bool)

/-- A failed open with -f may replace a regular target. In particular it
must not turn a dangling symlink into a new file at either path. -/
private def replaceRegular (prog : String) (src dst : FilePath) (policy : CopyPolicy)
    (update : Bool) (attrs : CopyAttributes) (source : CopyFile.Stat)
    (input : UInt32) : IO CopyResult := do
  let expected ← CopyFile.statPath dst.toString false
  let target ← if attrs.replaceEntry then pure expected else CopyFile.statPath dst.toString true
  if !attrs.replaceEntry && !target.regular then throw (IO.userError "expected a regular file")
  let sameFile := sameIdentity source target
  let sourceLink := (← src.symlinkMetadata).type == .symlink
  unless canReplace attrs.replaceEntry (← sameCopyName src dst) sameFile sourceLink source.links do
    reportError prog s!"'{src}' and '{dst}' are the same file"
    return .stop exitFail
  if update && (sameFile || inspectCopyTarget source target true == .current) then return .stop exitOk
  if !(← confirmIf (policy == .interactive) s!"{prog}: overwrite '{dst}'? ") then
    return .stop exitFail
  let (saved, staged) ← replaceCopyEntry src dst source expected attrs.backup fun tmp => do
    let some fd ← CopyFile.create tmp.toString | return none
    let identity ← (CopyFile.stat fd).toBaseIO
    try
      let written ← Descriptor.withFd fd (checkClose := true) fun output => do
        if let .error e := identity then throw e
        writeCopy prog dst attrs source input output true
      return some written
    catch e =>
      if let .ok original := identity then discardEntry tmp original
      throw e
  return .copied staged saved saved.isNone

/-- Create new files exclusively. On a collision, open without truncating and
check the handles we will actually use, including for recursive copies. -/
private def copyFile (prog : String) (src dst : FilePath) (policy : CopyPolicy)
    (update : Bool) (attrs : CopyAttributes) : IO UInt32 := do
  Descriptor.withFd (← CopyFile.openInput src.toString false) fun input => do
    let source ← CopyFile.stat input
    let key := if attrs.hardLinks.isSome && source.links > 1 then
      s!"{source.device}:{source.inode}" else ""
    if let some table := attrs.hardLinks then
      if let some (prior, expected) := (← table.get)[key]? then
        -- A later operand may have replaced a previously copied destination.
        -- Never link this source to the new occupant of that name.
        if let .ok current ← (CopyFile.statPath prior.toString false).toBaseIO then
          if sameIdentity expected current then
            return ← copyLinkEntry prog src dst (← src.metadata) policy update attrs
              (linkToPrior prior expected)
    let opened ← CopyFile.create dst.toString
    if opened.isNone && policy == .noClobber then return exitOk
    let mut dest := opened
    if opened.isNone && !attrs.replaceEntry then
      match ← (CopyFile.openExisting dst.toString).toBaseIO with
      | .ok fd => dest := some fd
      | .error e =>
          if update then
            let target ← CopyFile.statPath dst.toString true
            if inspectCopyTarget source target true == .current then return exitOk
          unless attrs.force do throw e
    -- A cross-device move may delete its source once we report success.
    let result : CopyResult ← match dest with
      | none => replaceRegular prog src dst policy update attrs source input
      | some fd => Descriptor.withFd fd (checkClose := true) fun output => do
          if opened.isNone then
            let destination ← CopyFile.stat output
            let target := inspectCopyTarget (← CopyFile.stat input) destination update
            if target == .sameFile then
              reportError prog s!"'{src}' and '{dst}' are the same file"
              return .stop exitFail
            if target == .current then return .stop exitOk
            if policy == .interactive then
              unless ← confirmIf true s!"{prog}: overwrite '{dst}'? " do return .stop exitFail
              -- Keep both original descriptors across renames, but never
              -- truncate a file newly installed at the input name.
              if let .ok now ← (CopyFile.statPath src.toString true).toBaseIO then
                if sameIdentity now destination then throw (IO.userError "source changed during copy")
            if target == .regular then
              if let some table := attrs.hardLinks then
                -- An in-place overwrite keeps its inode but changes the data.
                table.modify fun entries => entries.filter fun _ prior =>
                  !sameIdentity prior.2 destination
              CopyFile.truncate output
          let written ← writeCopy prog dst attrs source input output opened.isSome
          return .copied written none false
    match result with
    | .stop code => return code
    | .copied written saved removed =>
        if attrs.verbose then reportCopy prog src dst false saved removed
        if !key.isEmpty then
          if let some table := attrs.hardLinks then
            let canonical ← IO.FS.realPath dst
            checkEntry canonical written
            table.modify (·.insert key (canonical, written))
        return exitOk

private def copyDirectory (prog : String) (src dst : FilePath) (follow created : Bool)
    (attrs : CopyAttributes) (children : IO UInt32) : IO UInt32 := do
  if attrs.mode != .preserve && !attrs.owner && !attrs.timestamps && attrs.xattrs == .skip then
    -- Ordinary recursive copies need no open descriptors per ancestor. Before
    -- restoring a new directory's permissions, verify the reopened directory.
    unless created do return ← children
    let source ← CopyFile.statPath src.toString follow
    let target ← CopyFile.statPath dst.toString false
    let status ← children
    Descriptor.withFd (← CopyFile.openDirectory dst.toString) fun fd => do
      let current ← CopyFile.stat fd
      unless target.device == current.device && target.inode == current.inode do
        throw (IO.userError "destination directory changed during copy")
      applyCopyMode source current fd attrs.mode
    return status
  -- Pin both directories while preserving metadata. Delay read-only modes and
  -- timestamps until all children have been processed, even if a child failed.
  Descriptor.withFd (← CopyFile.openDirectory src.toString follow) fun input => do
    let source ← CopyFile.stat input
    Descriptor.withFd (← CopyFile.openDirectory dst.toString) fun output => do
      let status ← children
      discard <| finishCopy prog dst source input output created attrs
      return status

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
          let source ← CopyFile.statPath src.toString false
          let target := (← Filesystem.readLinkBytes src.toString).push 0
          return ← copyLinkEntry prog src dst md policy update attrs fun path => do
            unless ← createCopyLink target path.toString do return none
            let staged ← CopyFile.statPath path.toString false
            try
              if attrs.owner then source.applyOwner (.inr path.toString)
              if attrs.timestamps then source.applyTimes (.inr path.toString)
              return some staged
            catch e =>
              discardEntry path staged
              throw e
        if md.type == .file && attrs.linkSource then
          -- A source link shares metadata. Applying copy attributes here would
          -- change the caller's original file.
          let prior ← if follow then IO.FS.realPath src else pure src
          let expected ← CopyFile.statPath prior.toString false
          return ← copyLinkEntry prog src dst md policy update attrs (linkToPrior prior expected)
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
              -- Explicit replacement checks the entry, not its referent.
              unless md.type == .file && attrs.replaceEntry do
                reportError prog s!"'{src}' and '{dst}' are the same file"
                return exitFail
          | some .insideSource =>
              reportError prog s!"cannot copy '{src}' into itself, '{dst}'"
              return exitFail
          | none => parents := source :: ancestors
        if md.type == .dir then
          -- The user's directory operand was handled by the caller. A link at
          -- the computed entry must not redirect a recursive merge elsewhere.
          let created ← match ← dst.symlinkMetadata.toBaseIO with
            | .ok dest =>
                if dest.type != .dir then
                  reportError prog s!"cannot overwrite non-directory '{dst}' with directory '{src}'"
                  return exitFail
                pure false
            | .error (.noFileOrDirectory ..) =>
                Filesystem.createDirMode dst.toString 0o700 false
                pure true
            | .error e => throw e
          if created && attrs.verbose then reportCopy prog src dst true
          copyDirectory prog src dst follow created attrs do
            let mut status := exitOk
            for entry in ← src.readDir do
              let code ← copyRecursive prog entry.path (dst / entry.fileName)
                policy update links recursive attrs parents
              if code != exitOk then status := exitFail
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
