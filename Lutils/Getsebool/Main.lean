-- SPDX-License-Identifier: Apache-2.0
import Lutils.Getsebool.Query
import Lutils.Shared.Linux
import Lutils.Shared.TextApplet

namespace Lutils

open Linux

private def booleanDirectory (root : System.FilePath) : IO System.FilePath := do
  for path in [root / "sys/fs/selinux/booleans", root / "selinux/booleans"] do
    if ← path.isDir then return path
  throw (IO.userError "SELinux is disabled")

def runGetsebool : Applet :=
  TextApplet.run "getsebool [--sysroot DIR] (-a | NAME...)" fun args => do
    let query ← IO.ofExcept (Getsebool.parseQuery args)
    let dir ← booleanDirectory query.root
    let names ← match query.selection with
      | .all => entries dir.toString
      | .named first rest => pure (first :: rest)
    if names.isEmpty then IO.println "No booleans"
    for name in names do
      let raw ← IO.FS.readFile (dir / name)
      IO.println (← IO.ofExcept (Getsebool.renderState name raw))
    return exitOk

abbrev GetseboolApplet := AppletTag "getsebool" runGetsebool

end Lutils
