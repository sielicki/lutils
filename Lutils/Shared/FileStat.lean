-- SPDX-License-Identifier: Apache-2.0
namespace Lutils

/-- One stat or lstat snapshot. Field order matches lu_file_stat.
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

@[extern "lu_file_stat"] opaque FileStat.read (path : @& String) (follow : Bool) : IO FileStat

def FileStat.permissions (st : FileStat) : Nat := st.mode &&& 0o7777

def FileStat.kind (mode : Nat) : Char :=
  match mode &&& 0o170000 with
  | 0o040000 => 'd'
  | 0o120000 => 'l'
  | 0o010000 => 'p'
  | 0o020000 => 'c'
  | 0o060000 => 'b'
  | 0o140000 => 's'
  | _ => '-'

end Lutils
