-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils.Posix

@[extern "lu_login_name"] private opaque loginName : IO String
@[extern "lu_host_id"] private opaque hostId : IO UInt32
@[extern "lu_effective_uid"] opaque effectiveUid : IO UInt32
@[extern "lu_effective_gid"] opaque effectiveGid : IO UInt32
@[extern "lu_user_name"] private opaque userName? (uid : UInt32) : IO (Option String)
@[extern "lu_group_name"] private opaque groupName? (gid : UInt32) : IO (Option String)
@[extern "lu_user_id"] opaque userId (name : @& String) : IO UInt32
@[extern "lu_group_id"] opaque groupId (name : @& String) : IO UInt32
@[extern "lu_groups"] private opaque supplementaryGroups : IO (Array UInt32)

def userName (id : UInt32) : IO String := do
  return (← userName? id).getD (toString id)

def groupName (id : UInt32) : IO String := do
  return (← groupName? id).getD (toString id)

private def hostIdHexDigits : Nat := 8

def formatHostId (id : UInt32) : String :=
  padLeft hostIdHexDigits '0' (String.ofList (Nat.toDigits 16 id.toNat)).toLower

inductive IdentityField where
  | login | host | uid | gid | user | group

def identity : IdentityField → IO String
  | .login => loginName
  | .host => formatHostId <$> hostId
  | .uid => toString <$> effectiveUid
  | .gid => toString <$> effectiveGid
  | .group => effectiveGid >>= groupName
  | .user => do
    let some name ← userName? (← effectiveUid) | throw (IO.userError "unknown user ID")
    return name

def orderedGroups (primary : UInt32) (groups : List UInt32) : List UInt32 :=
  primary :: groups.filter (· != primary)

theorem orderedGroups_mem (primary id : UInt32) (groups : List UInt32) :
    id ∈ orderedGroups primary groups ↔ id = primary ∨ id ∈ groups := by
  by_cases h : id = primary <;> simp [orderedGroups, h]

def groupIds : IO (List UInt32) := do
  let groups ← supplementaryGroups
  return orderedGroups (← effectiveGid) groups.toList

#guard formatHostId 0xabc == "00000abc"
#guard formatHostId 0xffffffff == "ffffffff"
#guard orderedGroups 9 [4, 9, 2, 9, 4] == [9, 4, 2, 4]

structure Account where
  name : String
  gecos : String
  home : String
  shell : String
  gid : Nat

@[extern "lu_account_info"] opaque accountInfo (name : @& String) : IO Account
@[extern "lu_current_account"] private opaque currentAccount : IO Account
@[extern "lu_matching_ids"] private opaque matchingIds : IO Bool
@[extern "lu_set_gid"] private opaque setGroup (gid : UInt32) : IO Unit
@[extern "lu_set_env"] private opaque setVariable (key value : @& String) : IO Unit
@[extern "lu_exec_account"] private opaque execAccount (shell : @& String)
    (argv : @& Array String) (env : @& Option (Array String)) : IO Unit

inductive ShellRequest where
  | login (user : String) (preserve : Bool)
  | su (user : String) (command : Option String)
  | newgrp (group : Option String)

def Account.shellPath (a : Account) : String :=
  if a.shell.isEmpty then "/bin/sh" else a.shell

def shellArgs (a : Account) (request : ShellRequest) : Except String (Array String) :=
  let shell := a.shellPath
  let check (user : String) (argv : Array String) : Except String (Array String) :=
    if user = a.name then .ok argv else .error "only the current account is supported"
  match request with
  | .newgrp _ => .ok #[shell]
  | .login user _ => check user #["-" ++ (shell.splitOn "/").getLast?.getD shell]
  | .su user none => check user #[shell]
  | .su user (some cmd) => check user #[shell, "-c", cmd]

/-- The login environment switch never changes which account is accepted. -/
theorem login_current (a : Account) (user : String) (preserve : Bool) :
    (shellArgs a (.login user preserve)).toOption.isSome = true ↔ user = a.name := by
  by_cases h : user = a.name <;> simp [shellArgs, h, Except.toOption]

def loginFields (a : Account) : List (String × String) :=
  [("HOME", a.home), ("USER", a.name), ("LOGNAME", a.name), ("SHELL", a.shellPath)]

/-- The only inherited value in a clean login shell is TERM. -/
def loginEnvironment (a : Account) (term : Option String) : Array String :=
  let fields := loginFields a ++ term.toList.map (fun value => ("TERM", value))
  #["PATH=/usr/local/bin:/usr/bin:/bin"] ++ fields.toArray.map (fun (k, v) => k ++ "=" ++ v)

#guard (shellArgs ⟨"me", "", "/", "", 1⟩ (.login "me" false)).toOption == some #["-sh"]
#guard (shellArgs ⟨"me", "", "/", "", 1⟩ (.su "someone" (some "true"))).toOption.isNone
#guard loginEnvironment ⟨"me", "", "/home/me", "", 1⟩ (some "vt100") ==
  #["PATH=/usr/local/bin:/usr/bin:/bin", "HOME=/home/me", "USER=me", "LOGNAME=me",
    "SHELL=/bin/sh", "TERM=vt100"]

/-- No authentication or user change. The kernel checks setgid as the caller. -/
def accountShell (request : ShellRequest) : IO Unit := do
  unless ← matchingIds do throw (IO.userError "refusing set-id execution")
  if let .newgrp (some group) := request then
    let gid ← try groupId group catch _ =>
      throw (IO.userError s!"group '{group}' does not exist")
    setGroup gid
  let a ← currentAccount
  let args ← IO.ofExcept (shellArgs a request)
  if let .newgrp none := request then setGroup a.gid.toUInt32
  if let .login _ preserve := request then
    IO.Process.setCurrentDir a.home
    if !preserve then
      return ← execAccount a.shellPath args (some (loginEnvironment a (← IO.getEnv "TERM")))
    for (key, value) in loginFields a do setVariable key value
  execAccount a.shellPath args none

end Lutils.Posix
