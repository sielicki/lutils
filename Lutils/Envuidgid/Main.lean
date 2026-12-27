-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

private def accountNumber? (value : String) : Option Nat := do
  let id ← value.toNat?
  guard (id < 2 ^ 32)
  return id

private def userIds (user : String) : IO (Option (Nat × Nat)) := do
  let numeric := accountNumber? user
  for line in ← Linux.rows "/etc/passwd" do
    let name :: _ :: uidText :: gidText :: _ := line.splitOn ":" | continue
    let some uid := accountNumber? uidText | continue
    let some gid := accountNumber? gidText | continue
    if numeric == some uid || (numeric.isNone && name == user) then
      return some (uid, gid)
  -- A numeric user without a passwd entry gets the same numeric group.
  return numeric.map fun uid => (uid, uid)

private def groupId (group : String) : IO (Option Nat) := do
  if let some gid := accountNumber? group then return some gid
  for line in ← Linux.rows "/etc/group" do
    let name :: _ :: gid :: _ := line.splitOn ":" | continue
    if name == group then return accountNumber? gid
  return none

private def accountIds (spec : String) : IO (Option (Nat × Nat)) := do
  match spec.splitOn ":" with
  | [user] => userIds user
  | [user, group] =>
      let some (uid, _) ← userIds user | return none
      return (← groupId group).map fun gid => (uid, gid)
  | _ => return none

def runEnvuidgid : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "envuidgid USER[:GROUP] COMMAND [ARG]..." (args.take 1) then
    return code
  let spec :: cmd :: argv := args | do
    reportError prog "expected an account and a command"
    return exitFail
  let .ok ids ← (accountIds spec).toBaseIO | do
    reportError prog "cannot read account database"
    return exitFail
  let some (uid, gid) := ids | do
    reportError prog s!"unknown user/group {spec}"
    return exitFail
  try
    let child ← IO.Process.spawn {
      cmd, args := argv.toArray
      env := #[("UID", some (toString uid)), ("GID", some (toString gid))]
    }
    child.wait
  catch e =>
    reportFileError prog cmd e
    if let .noFileOrDirectory .. := e then return 127
    return 126

abbrev EnvuidgidApplet := AppletTag "envuidgid" runEnvuidgid

end Lutils
