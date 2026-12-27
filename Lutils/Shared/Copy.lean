-- SPDX-License-Identifier: Apache-2.0
/- Shared copy operations. -/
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
structure CopyAttributes where
  mode : CopyMode := .masked
  linkSource : Bool := false
  owner : Bool := false
  timestamps : Bool := false
  xattrs : CopyXattrs := .skip
  hardLinks : Option (IO.Ref (Std.HashMap String FilePath)) := none
  cloneAuto : Bool := false
  verbose : Bool := false

private def sameCopyOwner (src dst : CopyFile.Stat) : Bool :=
  src.uid == dst.uid && src.gid == dst.gid

private def applyCopyMode (src dst : CopyFile.Stat) (fd : UInt32) (mode : CopyMode) : IO Unit := do
  let mask ← if mode == .preserve then pure 0 else Filesystem.currentMask
  let bits := mode.permissions src.mode mask.toNat dst.directory (sameCopyOwner src dst)
  CopyFile.setMode fd bits.toUInt32

private def finishCopy (prog : String) (dest : FilePath) (src : CopyFile.Stat)
    (input fd : UInt32) (created : Bool) (attrs : CopyAttributes) : IO Unit := do
  let mut dst ← CopyFile.stat fd
  unless dst.regular || dst.directory do return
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
  Descriptor.withFd (← CopyFile.openInput src.toString false) fun input => do
    let source ← CopyFile.stat input
    let key := if attrs.hardLinks.isSome && source.links > 1 then
      s!"{source.device}:{source.inode}" else ""
    if let some table := attrs.hardLinks then
      if let some prior := (← table.get)[key]? then
        return ← copyLinkEntry prog src dst (← src.metadata) policy update attrs.verbose (linkToPrior prior)
    let opened ← CopyFile.create dst.toString
    if opened.isNone && policy == .noClobber then return exitOk
    let fd ← match opened with
      | some fd => pure fd
      | none => CopyFile.openExisting dst.toString
    -- A cross-device move may delete its source once we report success.
    let earlyExit : Option UInt32 ← Descriptor.withFd fd (checkClose := true) fun output => do
      if opened.isNone then
        let target := inspectCopyTarget (← CopyFile.stat input) (← CopyFile.stat output) update
        if target == .sameFile then
          reportError prog s!"'{src}' and '{dst}' are the same file"
          return some exitFail
        if target == .current then return some exitOk
        if !(← confirmIf (policy == .interactive) s!"{prog}: overwrite '{dst}'? ") then
          return some exitFail
        if target == .regular then CopyFile.truncate output
      let cloned ← if attrs.cloneAuto && opened.isSome then CopyFile.tryClone input output else pure false
      unless cloned do CopyFile.transfer input output
      finishCopy prog dst source input output opened.isSome attrs
      return none
    if let some status := earlyExit then return status
    if attrs.verbose then reportCopy prog src dst
    if !key.isEmpty then
      if let some table := attrs.hardLinks then
        let dest ← IO.FS.realPath dst
        table.modify (·.insert key dest)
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
    Descriptor.withFd (← CopyFile.openDirectory dst.toString false) fun fd => do
      let current ← CopyFile.stat fd
      unless target.device == current.device && target.inode == current.inode do
        throw (IO.userError "destination directory changed during copy")
      applyCopyMode source current fd attrs.mode
    return status
  -- Pin both directories while preserving metadata. Delay read-only modes and
  -- timestamps until all children have been processed, even if a child failed.
  Descriptor.withFd (← CopyFile.openDirectory src.toString follow) fun input => do
    let source ← CopyFile.stat input
    Descriptor.withFd (← CopyFile.openDirectory dst.toString false) fun output => do
      let status ← children
      finishCopy prog dst source input output created attrs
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
          return ← copyLinkEntry prog src dst md policy update attrs.verbose fun path => do
            unless ← createCopyLink target path.toString do return false
            if attrs.owner then source.applyOwner (.inr path.toString)
            if attrs.timestamps then source.applyTimes (.inr path.toString)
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
