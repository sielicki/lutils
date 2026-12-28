-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common
import Lutils.Shared.Descriptor
import Lutils.Shared.FileStat
import Lutils.Shared.PipeReader

/- Descriptor operations shared by cp, install and uudecode. -/

namespace Lutils.CopyFile

/-- Snapshot the open file before reading it, including both subsecond timestamps. -/
structure Stat where
  device : Nat
  inode : Nat
  links : Nat
  mode : Nat
  uid : Nat
  gid : Nat
  access : Int
  accessNs : Nat
  modified : Int
  modifiedNs : Nat
  regular : Bool
  directory : Bool

/-- Test the type bits explicitly. Unknown modes also display as '-' in find. -/
def Stat.ofSnapshot (s : FileStat.Snapshot) : Stat :=
  let file := s.info
  let kind := FileStat.typeBits file.mode
  { device := file.device, inode := file.inode, links := file.links, mode := file.permissions,
    uid := file.uid, gid := file.gid, access := s.access, accessNs := s.accessNs,
    modified := file.modified, modifiedNs := s.modifiedNs,
    regular := kind == FileStat.regularType, directory := kind == FileStat.directoryType }

theorem Stat.regular_not_directory (s : FileStat.Snapshot)
    (h : (Stat.ofSnapshot s).regular = true) : (Stat.ofSnapshot s).directory = false := by
  simp [Stat.ofSnapshot] at h
  simp [Stat.ofSnapshot, h, FileStat.regularType, FileStat.directoryType]

#guard
  let info : FileStat := ⟨12, 42, 0o106754, 2, 3, 4, 10, 8, -1, none⟩
  let snapshot : FileStat.Snapshot := ⟨info, -2, 42, 999999999⟩
  let src := Stat.ofSnapshot snapshot
  let classify := fun mode => Stat.ofSnapshot { snapshot with info := { info with mode := mode } }
  src.regular && src.mode == 0o6754 && src.links == 2 &&
    src.access == -2 && src.accessNs == 42 && src.modified == -1 && src.modifiedNs == 999999999 &&
    (classify 0o041755).directory && !(classify 0o120777).regular && !(classify 0o777).regular

def statPath (path : String) (follow : Bool) : IO Stat :=
  Stat.ofSnapshot <$> FileStat.snapshot path follow

def stat (fd : UInt32) : IO Stat := Stat.ofSnapshot <$> FileStat.fstat fd

@[extern "lu_cp_input"] opaque openInput (path : @& String) (nonblock : Bool) : IO UInt32
@[extern "lu_cp_directory"] private opaque openDirectoryRaw
    (path : @& String) (follow : Bool) : IO UInt32

/-- Reject a symlink in the final component by default. Patch uses this at each step. -/
def openDirectory (path : String) (follow : Bool := false) : IO UInt32 :=
  openDirectoryRaw path follow

@[extern "lu_cp_existing"] opaque openExisting (path : @& String) : IO UInt32
@[extern "lu_cp_create"] opaque create (path : @& String) : IO (Option UInt32)
@[extern "lu_cp_truncate"] opaque truncate (fd : UInt32) : IO Unit
@[extern "lu_cp_write"] opaque writeChunk (fd : UInt32) (bytes : @& ByteArray) : IO Unit
@[extern "lu_cp_clone"] opaque tryClone (input output : UInt32) : IO Bool
@[extern "lu_cp_mode"] opaque setMode (fd mode : UInt32) : IO Unit

def readChunk (fd : UInt32) : IO ByteArray :=
  Descriptor.readOnce fd ByteChunkSize.sixtyFourKiB.value.toUInt32

/-- Only symbolic links use a pathname. Both operations leave the referent untouched. -/
abbrev Target := UInt32 ⊕ String

@[extern "lu_cp_owner"] private opaque setOwner (target : @& Target) (uid gid : UInt32) : IO Unit
@[extern "lu_cp_times"] private opaque setTimes (target : @& Target)
    (access : Int64) (accessNs : UInt32) (modified : Int64) (modifiedNs : UInt32) : IO Unit

def Stat.applyOwner (source : Stat) (target : Target) : IO Unit :=
  setOwner target source.uid.toUInt32 source.gid.toUInt32

def Stat.applyTimes (source : Stat) (target : Target) : IO Unit :=
  setTimes target source.access.toInt64 source.accessNs.toUInt32
    source.modified.toInt64 source.modifiedNs.toUInt32

def transfer (input output : UInt32) : IO Unit := do
  repeat
    let chunk ← readChunk input
    if chunk.isEmpty then break
    writeChunk output chunk

/-- Keep partial copies private. Never look up the destination again after creation. -/
private def writeNew (dest : String) (mode : UInt32) (write : UInt32 → IO Unit) : IO Unit := do
  let some fd ← create dest | throw (IO.userError "File exists")
  Descriptor.withFd fd (checkClose := true) fun output => do
    write output
    setMode output mode

def save (dest : String) (mode : UInt32) (data : ByteArray) : IO Unit :=
  writeNew dest mode fun output => writeChunk output data

def install (src dest : String) (mode : UInt32) (timestampsFrom : String) : IO Unit := do
  Descriptor.withFd (← openInput src true) fun input => do
    let source ← stat input
    unless source.regular do throw (IO.userError "expected a regular file")
    let times ← if timestampsFrom.isEmpty || timestampsFrom == src then pure source
      else statPath timestampsFrom true
    writeNew dest mode fun output => do
      transfer input output
      unless timestampsFrom.isEmpty do times.applyTimes (.inl output)

end Lutils.CopyFile
