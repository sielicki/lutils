-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

/-- Read the standard or legacy SELinux mount, optionally in a mounted root. -/
def runGetenforce : Applet := linuxApplet "getenforce [--sysroot DIR]" fun args => do
  let root : System.FilePath ← match args with
    | [] => pure (System.FilePath.mk "/")
    | ["--sysroot", dir] => pure (System.FilePath.mk dir)
    | _ => usageError
  unless ← root.isDir do usageError
  for path in [root / "sys/fs/selinux/enforce", root / "selinux/enforce"] do
    match ← (textAt path.toString).toBaseIO with
    | .error (.noFileOrDirectory _ _ _) => continue
    | .error e => throw e
    | .ok "1" =>
        IO.println "Enforcing"
        return exitOk
    | .ok "0" =>
        IO.println "Permissive"
        return exitOk
    | .ok _ => throw (IO.userError "invalid SELinux enforcement state")
  IO.println "Disabled"
  return exitOk

abbrev GetenforceApplet := AppletTag "getenforce" runGetenforce

end Lutils
