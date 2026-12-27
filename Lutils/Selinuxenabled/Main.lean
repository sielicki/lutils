-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

/-- Both enforcing and permissive modes expose the SELinux control file.
The command reports availability through the exit status only. -/
def runSelinuxenabled : Applet := linuxApplet "selinuxenabled [--sysroot DIR]" fun args => do
  let root : System.FilePath ← match args with
    | [] => pure (System.FilePath.mk "/")
    | ["--sysroot", dir] => pure (System.FilePath.mk dir)
    | _ => usageError
  unless ← root.isDir do usageError
  for path in [root / "sys/fs/selinux/enforce", root / "selinux/enforce"] do
    if let .ok info ← path.metadata.toBaseIO then
      if info.type == .file then return exitOk
  return exitFail

abbrev SelinuxenabledApplet := AppletTag "selinuxenabled" runSelinuxenabled

end Lutils
