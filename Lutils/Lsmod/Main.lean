-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

/-- The compact BusyBox format exposes the complete kernel record, including
the live reference count, dependencies, module state and load address. -/
def runLsmod : Applet := linuxApplet "lsmod [--sysroot DIR]" fun args => do
  let root : System.FilePath ← match args with
    | [] => pure (System.FilePath.mk "/")
    | ["--sysroot", dir] => pure (System.FilePath.mk dir)
    | _ => usageError
  writeStdout (← IO.FS.readBinFile (root / "proc/modules"))
  return exitOk

abbrev LsmodApplet := AppletTag "lsmod" runLsmod

end Lutils
