-- SPDX-License-Identifier: Apache-2.0
import Lutils.Getsebool.Query
import Lutils.Shared.Linux
import Lutils.Shared.TextApplet

namespace Lutils

open Linux

def runGetsebool : Applet :=
  TextApplet.run "getsebool [--sysroot DIR] (-a | NAME...)" fun args => do
    let query ← IO.ofExcept (Getsebool.parseQuery args)
    let some dir ← query.directories.findM? (·.isDir)
      | throw (IO.userError "SELinux is disabled")
    let names ← match query.selection with
      | .all => entries dir.toString
      | .named names _ => pure names
    if names.isEmpty then IO.println "No booleans"
    for name in names do
      let raw ← IO.FS.readFile (dir / name)
      IO.println (← IO.ofExcept (Getsebool.renderState name raw))
    return exitOk

abbrev GetseboolApplet := AppletTag "getsebool" runGetsebool

end Lutils
