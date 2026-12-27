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

def FileStat.permissions (st : FileStat) : Nat := st.mode &&& 0o7777

def FileStat.typeBits (mode : Nat) : Nat := mode &&& 0o170000

def FileStat.kind (mode : Nat) : Char :=
  match FileStat.typeBits mode with
  | 0o040000 => 'd'
  | 0o120000 => 'l'
  | 0o010000 => 'p'
  | 0o020000 => 'c'
  | 0o060000 => 'b'
  | 0o140000 => 's'
  | _ => '-'

end Lutils
