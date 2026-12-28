-- SPDX-License-Identifier: Apache-2.0
/- Shared recursive remove support. -/
import Batteries.Data.Except
import Lutils.Shared.Common
import Lutils.Shared.FileStat
import Lutils.Shared.Path

namespace Lutils

open System (FilePath)

/-- Confirm interactively (`rm -i`); anything but y/es means no. -/
def confirm (question : String) : IO Bool := do
  let stderr ← IO.getStderr
  stderr.putStr question
  stderr.flush
  let stdin ← IO.getStdin
  let answer := (← stdin.getLine).trimAscii.copy
  return answer == "y" || answer == "Y" || answer == "yes"

/-- Ask only when interactive. The confirmation must be bound conditionally:
a `(← confirm ...)` nested inside `!interactive || ...` is hoisted by the
`do` elaborator and runs even when its result is short-circuited away. -/
def confirmIf (interactive : Bool) (question : String) : IO Bool :=
  if interactive then confirm question else pure true

/-- Print the GNU `rm -v` line for a removed file or directory. -/
def reportRemoved (verbose isDir : Bool) (path : FilePath) : IO Unit := do
  if verbose then
    IO.println (if isDir then s!"removed directory '{path}'" else s!"removed '{path}'")

/-- Reject a swapped symlink before checking for a bind mount of the root. -/
def checkRemovalDirectory (root dir : FileStat) : Except String Unit :=
  if FileStat.typeBits dir.mode ≠ FileStat.directoryType then .error "Not a directory"
  else if (dir.device, dir.inode) = (root.device, root.inode) then
    .error "refusing to remove the root directory"
  else .ok ()

theorem checkRemovalDirectory_iff (root dir : FileStat) :
    checkRemovalDirectory root dir = .ok () ↔
      FileStat.typeBits dir.mode = 0o040000 ∧
      (dir.device, dir.inode) ≠ (root.device, root.inode) := by
  unfold checkRemovalDirectory FileStat.directoryType
  split
  · simp_all
  · split <;> simp_all

#guard
  let root : FileStat := ⟨1, 2, 0o040755, 2, 0, 0, 0, 0, 0, none⟩
  checkRemovalDirectory root { root with mode := 0o120777 } = .error "Not a directory" ∧
  checkRemovalDirectory root { root with mode := 0o040700 } =
    .error "refusing to remove the root directory" ∧
  checkRemovalDirectory root { root with device := 2 } = .ok () ∧
  checkRemovalDirectory root { root with inode := 3 } = .ok ()

/-- The operand's device is rechecked after confirmation. Only
`--one-file-system` carries that restriction into the subtree. -/
structure RemovalBoundary where
  device : Option Nat := none
  oneFileSystem : Bool := false
  deriving DecidableEq

def RemovalBoundary.crosses (boundary : RemovalBoundary) (device : Nat) : Bool :=
  boundary.device.any (device != ·)

def RemovalBoundary.enter (boundary : RemovalBoundary) (device : Nat) : Option RemovalBoundary :=
  if boundary.crosses device then none
  else if boundary.oneFileSystem then some ⟨some device, true⟩
  else some {}

/-- Descending with a filesystem limit preserves the original device at every level. -/
theorem RemovalBoundary.enter_tree (origin device : Nat) :
    (RemovalBoundary.mk (some origin) true).enter device =
      if device = origin then some ⟨some origin, true⟩ else none := by
  by_cases h : device = origin <;> simp [enter, crosses, h]

#guard (RemovalBoundary.mk (some 2) false).enter 3 = none
#guard (RemovalBoundary.mk (some 2) false).enter 2 = some {}
#guard (RemovalBoundary.mk (some 2) true).enter 3 = none

/-- A parent may be replaced while a prompt is open. Recheck the final entry
without following a symlink, including for files reached through that parent. -/
def RemovalBoundary.confirmRemoval (boundary : RemovalBoundary) (interactive : Bool)
    (path : FilePath) (question : String) : IO Bool := do
  if boundary.device.isNone then return ← confirmIf interactive question
  let entry := stripTrailingSlashes path.toString
  let before ← if interactive then some <$> FileStat.read entry false else pure none
  unless ← confirmIf interactive question do return false
  let current ← FileStat.read entry false
  if boundary.crosses current.device then throw (IO.userError "on a different device")
  if let some original := before then
    if (original.device, original.inode) != (current.device, current.inode) then
      throw (IO.userError "entry changed during confirmation")
  return true

partial def removeRecursive (prog : String) (force interactive verbose : Bool)
    (path : FilePath) (boundary : RemovalBoundary := {}) : IO UInt32 := do
  match ← path.symlinkMetadata.toBaseIO with
  | .error e =>
      if force then
        if let .noFileOrDirectory .. := e then return exitOk
      reportError prog s!"cannot remove '{path}': {describeError e}"
      return exitFail
  | .ok md =>
      try
        if md.type == .dir then
          if !(← confirmIf interactive s!"{prog}: descend into directory '{path}'? ") then
            return exitOk
          -- Recheck after confirmation, without following a replacement symlink.
          let root ← FileStat.read "/" true
          let dir ← FileStat.read (stripTrailingSlashes path.toString) false
          IO.ofExcept (checkRemovalDirectory root dir)
          let some below := boundary.enter dir.device | do
            reportError prog s!"skipping '{path}', since it's on a different device"
            return exitFail
          let mut status := exitOk
          for entry in ← path.readDir do
            let code ← removeRecursive prog force interactive verbose entry.path below
            if code != exitOk then status := exitFail
          -- Leave ancestors of a skipped mount in place.
          if boundary.oneFileSystem && status != exitOk then return status
          if (← boundary.confirmRemoval interactive path s!"{prog}: remove directory '{path}'? ") then
            IO.FS.removeDir path
            reportRemoved verbose true path
          return status
        else
          if (← boundary.confirmRemoval interactive path s!"{prog}: remove '{path}'? ") then
            IO.FS.removeFile path
            reportRemoved verbose false path
          return exitOk
      catch e =>
        if force then
          if let .noFileOrDirectory .. := e then return exitOk
        reportError prog s!"cannot remove '{path}': {describeError e}"
        return exitFail

end Lutils
