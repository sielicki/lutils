-- SPDX-License-Identifier: Apache-2.0
namespace Lutils

/-- Common metadata from stat, lstat or fstat.
The Linux device-number pair is distinct from the containing filesystem. -/
structure FileStat where
  device : Nat
  inode : Nat
  mode : Nat
  links : Nat
  uid : Nat
  gid : Nat
  size : Int
  blocks : Nat
  modified : Int
  rdev : Option (Nat × Nat)

/-- Both timestamps come from the same syscall as the file identity.
The boxed fields of this record and FileStat match native/find.cpp. -/
structure FileStat.Snapshot where
  info : FileStat
  access : Int
  accessNs : Nat
  modifiedNs : Nat

@[extern "lu_file_stat"] opaque FileStat.snapshot (path : @& String) (follow : Bool) :
    IO FileStat.Snapshot
@[extern "lu_file_fstat"] opaque FileStat.fstat (fd : UInt32) : IO FileStat.Snapshot

def FileStat.read (path : String) (follow : Bool) : IO FileStat :=
  FileStat.Snapshot.info <$> FileStat.snapshot path follow

/-- The unit of st_blocks, also reported by stat %B. -/
def FileStat.bytesPerBlock : Nat := 512

def FileStat.permissionMask : Nat := 0o7777
def FileStat.executeMask : Nat := 0o111
def FileStat.typeMask : Nat := 0o170000

-- File type codes in the st_mode field, masked by S_IFMT.
@[match_pattern] def FileStat.fifoType : Nat := 0o010000
@[match_pattern] def FileStat.charDeviceType : Nat := 0o020000
@[match_pattern] def FileStat.directoryType : Nat := 0o040000
@[match_pattern] def FileStat.blockDeviceType : Nat := 0o060000
@[match_pattern] def FileStat.regularType : Nat := 0o100000
@[match_pattern] def FileStat.symlinkType : Nat := 0o120000
@[match_pattern] def FileStat.socketType : Nat := 0o140000

def FileStat.permissions (st : FileStat) : Nat := st.mode &&& FileStat.permissionMask

def FileStat.typeBits (mode : Nat) : Nat := mode &&& FileStat.typeMask

def FileStat.kind (mode : Nat) : Char :=
  match FileStat.typeBits mode with
  | FileStat.directoryType => 'd'
  | FileStat.symlinkType => 'l'
  | FileStat.fifoType => 'p'
  | FileStat.charDeviceType => 'c'
  | FileStat.blockDeviceType => 'b'
  | FileStat.socketType => 's'
  | _ => '-'

end Lutils
