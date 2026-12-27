-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
import Lutils.Shared.Linux

namespace Lutils

open Linux

namespace Sestatus

def parseRoot : List String → Option System.FilePath
  | [] => some (System.FilePath.mk "/")
  | ["--sysroot", dir] => some (System.FilePath.mk dir)
  | _ => none

def parseMode (state : String) : Except String String :=
  if state = "1" then .ok "enforcing"
  else if state = "0" then .ok "permissive"
  else .error "invalid SELinux enforcement state"

theorem parseMode_iff (state mode : String) :
    parseMode state = .ok mode ↔
      (state = "1" ∧ "enforcing" = mode) ∨ (state = "0" ∧ "permissive" = mode) := by
  unfold parseMode
  split
  · subst state
    simp +decide
  · split <;> simp_all

def statusLine (label value : String) : String :=
  label ++ String.ofList (List.replicate (max 1 (32 - label.length)) ' ') ++ value

private def setting? (key line : String) : Option String := do
  let entry := (line.splitOn "#").headD ""
  let [name, value] := entry.splitOn "=" | none
  if name.trimAscii.copy == key then some value.trimAscii.copy else none

/-- Keep policy parsing errors at the version row so earlier lines still print. -/
def enabledReport (mount mode config : String) (policy : Option String) :
    List (Except String String) :=
  let lines := (linesOf config).1
  let configured (key label : String) : List (Except String String) :=
    (lines.findSome? (setting? key)).toList.map fun value => .ok (statusLine label value)
  [.ok (statusLine "SELinux status:" "enabled"),
   .ok (statusLine "SELinuxfs mount:" ("/" ++ mount)),
   .ok (statusLine "Current mode:" mode)] ++
    configured "SELINUX" "Mode from config file:" ++
    policy.toList.map (fun raw => (statusLine "Policy version:" ∘ toString) <$> parseNumber raw) ++
    configured "SELINUXTYPE" "Policy from config file:"

theorem enabledReport_error_iff (mount mode config message : String) (policy : Option String) :
    .error message ∈ enabledReport mount mode config policy ↔
      ∃ raw, policy = some raw ∧ parseNumber raw = .error message := by
  cases policy with
  | none => simp [enabledReport]
  | some raw => cases h : parseNumber raw <;> simp [enabledReport, h, eq_comm]

#guard (parseRoot ["--sysroot", "root"]).map (·.toString) == some "root"
#guard (parseRoot ["--sysroot=root"]).isNone
#guard parseMode "01" = .error "invalid SELinux enforcement state"
#guard enabledReport "selinux" "permissive" "" none =
  [.ok "SELinux status:                 enabled",
   .ok "SELinuxfs mount:                /selinux",
   .ok "Current mode:                   permissive"]
#guard enabledReport "sys/fs/selinux" "enforcing"
    "# SELINUX=disabled\nSELINUX = permissive # comment\nSELINUX=enforcing\nSELINUXTYPE=targeted"
    (some "bad") =
  [.ok "SELinux status:                 enabled",
   .ok "SELinuxfs mount:                /sys/fs/selinux",
   .ok "Current mode:                   enforcing",
   .ok "Mode from config file:          permissive",
   .error "invalid number: bad",
   .ok "Policy from config file:        targeted"]

end Sestatus

private def statusFile (path : System.FilePath) : IO (Option String) := do
  match ← (textAt path.toString).toBaseIO with
  | .error (.noFileOrDirectory ..) => return none
  | .error e => throw e
  | .ok s => return some s

def runSestatus : Applet := linuxApplet "sestatus [--sysroot DIR]" fun args => do
  let some root := Sestatus.parseRoot args | usageError
  unless ← root.isDir do usageError
  for mount in ["sys/fs/selinux", "selinux"] do
    let dir := root / mount
    let some state ← statusFile (dir / "enforce") | continue
    let mode ← IO.ofExcept (Sestatus.parseMode state)
    let config := (← statusFile (root / "etc/selinux/config")).getD ""
    let policy ← statusFile (dir / "policyvers")
    for line in Sestatus.enabledReport mount mode config policy do
      IO.println (← IO.ofExcept line)
    return exitOk
  IO.println (Sestatus.statusLine "SELinux status:" "disabled")
  return exitOk

abbrev SestatusApplet := AppletTag "sestatus" runSestatus

end Lutils
