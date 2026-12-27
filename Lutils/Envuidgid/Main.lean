-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

namespace Envuidgid

abbrev AccountId := Fin (2 ^ 32)

def accountNumber? (value : String) : Option AccountId :=
  match value.toNat? with
  | some n => if h : n < 2 ^ 32 then some ⟨n, h⟩ else none
  | none => none

/-- Decoding succeeds exactly for an in-range decimal value, without truncation. -/
theorem accountNumber_exact (value : String) (n : Nat) :
    (accountNumber? value).map Fin.val = some n ↔
      value.toNat? = some n ∧ n < 2 ^ 32 := by
  unfold accountNumber?
  cases value.toNat? with
  | none => simp
  | some m => by_cases h : m < 2 ^ 32 <;> simp [h] <;> omega

def userIds (user : String) (passwd : List String) : Option (AccountId × AccountId) := do
  let numeric := accountNumber? user
  for line in passwd do
    let name :: _ :: uidText :: gidText :: _ := line.splitOn ":" | continue
    let some uid := accountNumber? uidText | continue
    let some gid := accountNumber? gidText | continue
    if numeric == some uid || (numeric.isNone && name == user) then
      return (uid, gid)
  -- A numeric user without a passwd entry gets the same numeric group.
  numeric.map fun uid => (uid, uid)

def namedGroupId (group : String) (groups : List String) : Option AccountId := do
  let gid ← groups.findSome? fun line =>
    match line.splitOn ":" with
    | name :: _ :: gid :: _ => if name == group then some gid else none
    | _ => none
  accountNumber? gid

structure Command where
  spec : String
  user : String
  group : Option String
  cmd : String
  argv : List String

def parse : List String → Except String Command
  | spec :: cmd :: argv =>
    match spec.splitOn ":" with
    | [user] => .ok ⟨spec, user, none, cmd, argv⟩
    | [user, group] => .ok ⟨spec, user, some group, cmd, argv⟩
    | _ => .error s!"unknown user/group {spec}"
  | _ => .error "expected an account and a command"

/-- Account parsing leaves the entire child command line untouched. -/
theorem parse_child (spec cmd : String) (argv : List String) (c : Command)
    (h : parse (spec :: cmd :: argv) = .ok c) : c.cmd :: c.argv = cmd :: argv := by
  simp only [parse] at h
  split at h <;> cases h <;> rfl

#guard (accountNumber? "4294967295").map Fin.val == some 4294967295
#guard (accountNumber? "4294967296").isNone
#guard userIds "007" ["007:x:1:2", "u:x:7:9"] == some (7, 9)
#guard userIds "7" [] == some (7, 7)
#guard userIds "u" ["u:x:7:bad", "u:x:8:9"] == some (8, 9)
#guard (namedGroupId "g" ["g:x:bad", "g:x:9"]).isNone
#guard (parse ["u:g", "cmd", "--help"]).toOption.any fun c =>
  c.user == "u" && c.group == some "g" && c.cmd == "cmd" && c.argv == ["--help"]
#guard (parse ["u:g:extra", "cmd"]).toOption.isNone
#guard (parse ["u"]).toOption.isNone

private def accountIds (c : Command) : IO (Option (AccountId × AccountId)) := do
  let some (uid, primary) := userIds c.user (← Linux.rows "/etc/passwd") | return none
  let some group := c.group | return some (uid, primary)
  if let some gid := accountNumber? group then return some (uid, gid)
  return (namedGroupId group (← Linux.rows "/etc/group")).map fun gid => (uid, gid)

end Envuidgid

def runEnvuidgid : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "envuidgid USER[:GROUP] COMMAND [ARG]..." (args.take 1) then
    return code
  let c ← match Envuidgid.parse args with
    | .ok c => pure c
    | .error msg =>
      reportError prog msg
      return exitFail
  let .ok ids ← (Envuidgid.accountIds c).toBaseIO | do
    reportError prog "cannot read account database"
    return exitFail
  let some (uid, gid) := ids | do
    reportError prog s!"unknown user/group {c.spec}"
    return exitFail
  try
    let child ← IO.Process.spawn {
      cmd := c.cmd, args := c.argv.toArray
      env := #[("UID", some (toString uid.val)), ("GID", some (toString gid.val))]
    }
    child.wait
  catch e =>
    reportFileError prog c.cmd e
    if let .noFileOrDirectory .. := e then return 127
    return 126

abbrev EnvuidgidApplet := AppletTag "envuidgid" runEnvuidgid

end Lutils
