-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Acl.Text
import Lutils.Shared.Descriptor
import Lutils.Shared.FileStat
import Lutils.Shared.Posix
import Lutils.Shared.Xattr

namespace Lutils.Acl

@[extern "lu_acl_pin"] private opaque pin (path : @& String) : IO UInt32

private def accessKey := "system.posix_acl_access"

def resolve (group : Bool) (name : String) : IO Nat := do
  if let some id := name.toNat? then
    if id ≥ undefinedId then Posix.invalid "Invalid argument"
    return id
  let lookup := if group then Posix.groupId else Posix.userId
  let .ok id ← (lookup name).toBaseIO | Posix.invalid "Invalid argument"
  return id.toNat

def displayName (group : Bool) (id : Nat) : IO String :=
  if group then Posix.groupName id.toUInt32 else Posix.userName id.toUInt32

private def parseSpec (spec : String) : IO Entries := do
  let some entries := parse spec | Posix.invalid "Invalid argument"
  entries.mapM (mapQualifierM resolve)

private def read (path : String) (isDefault : Bool := false)
    (fallbackMode : Option Nat := none) : IO Entries := do
  let key := if isDefault then "system.posix_acl_default" else accessKey
  match ← Xattr.read? path key false with
  | some data =>
    let some entries := decode data | Posix.invalid "Invalid argument"
    return entries
  | none =>
    if isDefault then return []
    if let some mode := fallbackMode then return fromMode mode
    return fromMode (← FileStat.read path true).mode

private def write (path : String) (entries : Entries) : IO Unit := do
  let some data := encode entries | Posix.invalid "Invalid argument"
  Xattr.write path accessKey (some data) false

def replaceAccess (path spec : String) : IO Unit := do
  write path (← parseSpec spec)

/-- Pin the inode without opening it for data IO, then read and replace the
ACL through the same descriptor even if the original path changes. -/
def updateAccess (path : String) (edit : Entries → Except String Entries) : IO Unit := do
  Descriptor.withFd (← pin path) fun fd => do
    let pinned := s!"/proc/self/fd/{fd}"
    let entries ← read pinned
    write pinned (← IO.ofExcept (edit entries))

/-- Plan both lists against the same pinned inode. A missing result means that
the corresponding ACL is unchanged, while an empty default removes the xattr. -/
def updateAcls (path : String) (includeDefaults testOnly : Bool)
    (edit : Entries → Entries → Except String (Entries × Entries)) :
    IO (Option Entries × Option Entries) := do
  Descriptor.withFd (← pin path) fun fd => do
    let pinned := s!"/proc/self/fd/{fd}"
    let oldAccess ← read pinned
    let oldDefault ← if includeDefaults then read pinned true else pure []
    let (access, defaults) ← IO.ofExcept (edit oldAccess oldDefault)
    let accessChange := if access == oldAccess then none else some access
    let defaultChange := if defaults == oldDefault then none else some defaults
    -- Reject a default on a regular file before a mixed edit can change
    -- the access ACL. Previews and writes check the same target.
    if defaultChange.isSome && !defaults.isEmpty then
      if FileStat.kind (← FileStat.read pinned true).mode != 'd' then
        Posix.invalid "Only directories can have default ACLs"
    unless testOnly do
      if let some entries := accessChange then write pinned entries
      if let some entries := defaultChange then
        let key := "system.posix_acl_default"
        if entries.isEmpty then
          Xattr.write pinned key none false
        else
          let some data := encode entries | Posix.invalid "Invalid argument"
          Xattr.write pinned key (some data) false
    return (accessChange, defaultChange)

def modifyAccess (path spec : String) : IO Unit := do
  let changes ← parseSpec spec
  updateAccess path fun entries => .ok (modify entries changes)

private def formatId (numeric group : Bool) (id : Nat) : IO String :=
  if numeric then pure (toString id) else displayName group id

def displayEntries (path : String) (isDefault numeric : Bool)
    (fallbackMode : Option Nat := none) : IO (List (Entry String)) := do
  let entries ← read path isDefault fallbackMode
  entries.mapM (mapQualifierM (formatId numeric))

def text (path : String) (short isDefault : Bool) : IO String :=
  render short <$> displayEntries path isDefault false

private def setuidBit : Nat := 11
private def setgidBit : Nat := 10
private def stickyBit : Nat := 9

private def flags (mode : Nat) : String :=
  String.ofList [if mode.testBit setuidBit then 's' else '-',
    if mode.testBit setgidBit then 's' else '-', if mode.testBit stickyBit then 't' else '-']

#guard flags 0o4755 == "s--"
#guard flags 0o3777 == "-st"

structure Header where
  owner : String
  group : String
  flags : String

def headerOf (info : FileStat) (numeric : Bool) : IO Header := do
  return ⟨← formatId numeric false info.uid, ← formatId numeric true info.gid, flags info.mode⟩

def header (path : String) : IO Header := do
  headerOf (← FileStat.read path true) false

end Lutils.Acl
