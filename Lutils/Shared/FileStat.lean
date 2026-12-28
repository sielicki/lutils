-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.FileType
import Lutils.Shared.PermissionBits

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

def FileStat.permissions (st : FileStat) : Nat := st.mode &&& Mode.permissionMask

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
