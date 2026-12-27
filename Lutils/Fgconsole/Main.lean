-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

/-- sysfs publishes the foreground virtual terminal as ttyN. -/
def runFgconsole : Applet := linuxApplet "fgconsole [--sysroot DIR]" fun args => do
  let root : System.FilePath ← match args with
    | [] => pure (System.FilePath.mk "/")
    | ["--sysroot", dir] => pure (System.FilePath.mk dir)
    | _ => usageError
  let name ← textAt (root / "sys/class/tty/tty0/active").toString
  let some vt := (name.drop 3).copy.toNat? | throw (IO.userError "invalid active terminal")
  unless name.startsWith "tty" && vt > 0 do throw (IO.userError "invalid active terminal")
  IO.println vt
  return exitOk

abbrev FgconsoleApplet := AppletTag "fgconsole" runFgconsole

end Lutils
