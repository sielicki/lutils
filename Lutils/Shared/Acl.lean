-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Acl.Text
import Lutils.Shared.Posix

namespace Lutils.Acl

private structure FileInfo where
  mode : UInt32
  uid : UInt32
  gid : UInt32

@[extern "lu_acl_stat"] private opaque stat (path : @& String) : IO FileInfo
@[extern "lu_acl_id"] private opaque lookupId (group : Bool) (name : @& String) : IO UInt32
@[extern "lu_acl_name"] private opaque lookupName (group : Bool) (id : UInt32) : IO String
@[extern "lu_acl_getxattr"] private opaque getAttr (path key : @& String) : IO (Option ByteArray)
@[extern "lu_acl_setxattr"] private opaque setAttr (path key : @& String) (data : @& ByteArray) : IO Unit
@[extern "lu_acl_pin"] private opaque pin (path : @& String) : IO UInt32
@[extern "lu_acl_unpin"] private opaque unpin (fd : UInt32) : IO Unit

private def accessKey := "system.posix_acl_access"

private def resolve (group : Bool) (name : String) : IO Nat := do
  if let some id := name.toNat? then
    if id ≥ undefinedId then Posix.invalid "Invalid argument"
    return id
  return (← lookupId group name).toNat

private def displayName (group : Bool) (id : Nat) : IO String := do
  let name ← lookupName group id.toUInt32
  return if name.isEmpty then toString id else name

private def parseSpec (spec : String) : IO Entries := do
  let some entries := parse spec | Posix.invalid "Invalid argument"
  entries.mapM (mapQualifierM resolve)

private def read (path : String) (isDefault : Bool := false) : IO Entries := do
  let key := if isDefault then "system.posix_acl_default" else accessKey
  match ← getAttr path key with
  | some data =>
    let some entries := decode data | Posix.invalid "Invalid argument"
    return entries
  | none =>
    if isDefault then return []
    return fromMode (← stat path).mode.toNat

private def write (path : String) (entries : Entries) : IO Unit := do
  let some data := encode entries | Posix.invalid "Invalid argument"
  setAttr path accessKey data

def replaceAccess (path spec : String) : IO Unit := do
  write path (← parseSpec spec)

/-- Pin the inode without opening it for data IO, then read and replace the
ACL through the same descriptor even if the original path changes. -/
def updateAccess (path : String) (edit : Entries → Except String Entries) : IO Unit := do
  let fd ← pin path
  try
    let pinned := s!"/proc/self/fd/{fd}"
    let entries ← read pinned
    write pinned (← IO.ofExcept (edit entries))
  finally
    unpin fd

def modifyAccess (path spec : String) : IO Unit := do
  let changes ← parseSpec spec
  updateAccess path fun entries => .ok (modify entries changes)

def text (path : String) (short isDefault : Bool) : IO String := do
  let entries ← read path isDefault
  return render short (← entries.mapM (mapQualifierM displayName))

private def flags (mode : Nat) : String :=
  String.ofList [if mode.testBit 11 then 's' else '-', if mode.testBit 10 then 's' else '-',
    if mode.testBit 9 then 't' else '-']

#guard flags 0o4755 == "s--"
#guard flags 0o3777 == "-st"

structure Header where
  owner : String
  group : String
  flags : String

def header (path : String) : IO Header := do
  let info ← stat path
  return ⟨← displayName false info.uid.toNat, ← displayName true info.gid.toNat,
    flags info.mode.toNat⟩

end Lutils.Acl
