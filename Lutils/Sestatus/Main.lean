-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

private def statusLine (label value : String) : IO Unit :=
  IO.println (label ++ String.ofList (List.replicate (max 1 (32 - label.length)) ' ') ++ value)

private def statusFile (path : System.FilePath) : IO (Option String) := do
  match ← (textAt path.toString).toBaseIO with
  | .error (.noFileOrDirectory ..) => return none
  | .error e => throw e
  | .ok s => return some s

private def selinuxSetting (config key : String) : Option String := do
  for line in (linesOf config).1 do
    let entry := (line.splitOn "#").headD ""
    if let [name, value] := entry.splitOn "=" then
      if name.trimAscii.copy == key then return value.trimAscii.copy
  none

def runSestatus : Applet := linuxApplet "sestatus [--sysroot DIR]" fun args => do
  let root : System.FilePath ← match args with
    | [] => pure (System.FilePath.mk "/")
    | ["--sysroot", dir] => pure (System.FilePath.mk dir)
    | _ => usageError
  unless ← root.isDir do usageError
  for mount in ["sys/fs/selinux", "selinux"] do
    let dir := root / mount
    let some state ← statusFile (dir / "enforce") | continue
    let mode ← match state with
      | "1" => pure "enforcing"
      | "0" => pure "permissive"
      | _ => throw (IO.userError "invalid SELinux enforcement state")
    let config := (← statusFile (root / "etc/selinux/config")).getD ""
    let policy ← statusFile (dir / "policyvers")
    statusLine "SELinux status:" "enabled"
    statusLine "SELinuxfs mount:" ("/" ++ mount)
    statusLine "Current mode:" mode
    if let some configured := selinuxSetting config "SELINUX" then
      statusLine "Mode from config file:" configured
    if let some versionText := policy then
      statusLine "Policy version:" (toString (← number versionText))
    if let some kind := selinuxSetting config "SELINUXTYPE" then
      statusLine "Policy from config file:" kind
    return exitOk
  statusLine "SELinux status:" "disabled"
  return exitOk

abbrev SestatusApplet := AppletTag "sestatus" runSestatus

end Lutils
