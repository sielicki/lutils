-- SPDX-License-Identifier: Apache-2.0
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

@[extern "lu_cp_stat_path"] opaque statPath (path : @& String) (follow : Bool) : IO Stat
@[extern "lu_cp_fstat"] opaque stat (fd : UInt32) : IO Stat
@[extern "lu_cp_input"] opaque openInput (path : @& String) (nonblock : Bool) : IO UInt32
@[extern "lu_cp_directory"] opaque openDirectory (path : @& String) : IO UInt32
@[extern "lu_cp_existing"] opaque openExisting (path : @& String) : IO UInt32
@[extern "lu_cp_create"] opaque create (path : @& String) : IO (Option UInt32)
@[extern "lu_cp_close"] private opaque closeFd (fd : UInt32) : IO Unit
@[extern "lu_cp_truncate"] opaque truncate (fd : UInt32) : IO Unit
@[extern "lu_cp_read"] private opaque readChunk (fd : UInt32) : IO ByteArray
@[extern "lu_cp_write"] private opaque writeChunk (fd : UInt32) (bytes : @& ByteArray) : IO Unit
@[extern "lu_cp_clone"] opaque tryClone (input output : UInt32) : IO Bool
@[extern "lu_cp_mode"] opaque setMode (fd mode : UInt32) : IO Unit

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

/-- Close exactly once. Report a delayed write error only if the copy itself succeeded. -/
def withFd {α : Type} (fd : UInt32) (body : UInt32 → IO α) (checkClose : Bool := false) : IO α := do
  let result ← (body fd).toBaseIO
  let closed ← (closeFd fd).toBaseIO
  match result with
  | .error e => throw e
  | .ok value =>
    if checkClose then
      if let .error e := closed then throw e
    return value

def transfer (input output : UInt32) : IO Unit := do
  repeat
    let chunk ← readChunk input
    if chunk.isEmpty then break
    writeChunk output chunk

/-- Keep partial copies private. Never look up the destination again after creation. -/
private def writeNew (dest : String) (mode : UInt32) (write : UInt32 → IO Unit) : IO Unit := do
  let some fd ← create dest | throw (IO.userError "File exists")
  withFd fd (checkClose := true) fun output => do
    write output
    setMode output mode

def save (dest : String) (mode : UInt32) (data : ByteArray) : IO Unit :=
  writeNew dest mode fun output => writeChunk output data

def install (src dest : String) (mode : UInt32) (timestampsFrom : String) : IO Unit := do
  withFd (← openInput src true) fun input => do
    let source ← stat input
    unless source.regular do throw (IO.userError "expected a regular file")
    let times ← if timestampsFrom.isEmpty || timestampsFrom == src then pure source
      else statPath timestampsFrom true
    writeNew dest mode fun output => do
      transfer input output
      unless timestampsFrom.isEmpty do times.applyTimes (.inl output)

end Lutils.CopyFile
