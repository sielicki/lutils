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
  if FileStat.typeBits dir.mode ≠ 0o040000 then .error "Not a directory"
  else if (dir.device, dir.inode) = (root.device, root.inode) then
    .error "refusing to remove the root directory"
  else .ok ()

theorem checkRemovalDirectory_iff (root dir : FileStat) :
    checkRemovalDirectory root dir = .ok () ↔
      FileStat.typeBits dir.mode = 0o040000 ∧
      (dir.device, dir.inode) ≠ (root.device, root.inode) := by
  unfold checkRemovalDirectory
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

partial def removeRecursive (prog : String) (force interactive verbose : Bool)
    (path : FilePath) : IO UInt32 := do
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
          let mut status := exitOk
          for entry in ← path.readDir do
            let code ← removeRecursive prog force interactive verbose entry.path
            if code != exitOk then status := exitFail
          if (← confirmIf interactive s!"{prog}: remove directory '{path}'? ") then
            IO.FS.removeDir path
            reportRemoved verbose true path
          return status
        else
          if (← confirmIf interactive s!"{prog}: remove '{path}'? ") then
            IO.FS.removeFile path
            reportRemoved verbose false path
          return exitOk
      catch e =>
        if force then
          if let .noFileOrDirectory .. := e then return exitOk
        reportError prog s!"cannot remove '{path}': {describeError e}"
        return exitFail

end Lutils
