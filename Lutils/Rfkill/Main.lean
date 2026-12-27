-- SPDX-License-Identifier: Apache-2.0
import Lutils.Rfkill.Query
import Lutils.Shared.Linux
import Lutils.Shared.TextApplet

namespace Lutils

private def readBlocked (path : System.FilePath) : IO Bool := do
  IO.ofExcept (Rfkill.parseBlocked path (← Linux.textAt path.toString))

def runRfkill : Applet :=
  TextApplet.run "rfkill [--sysroot DIR] list [ID|TYPE]" fun args => do
    let query ← IO.ofExcept (Rfkill.parseQuery args)
    let entries ← Linux.entries query.base.toString
    for i in query.selection.indices entries do
      let dir := query.base / s!"rfkill{i}"
      let kind ← Linux.textAt (dir / "type").toString
      unless query.selection.accepts kind do continue
      let name ← Linux.textAt (dir / "name").toString
      let soft ← readBlocked (dir / "soft")
      let hard ← readBlocked (dir / "hard")
      IO.println (Rfkill.report i name kind soft hard)
    return exitOk

abbrev RfkillApplet := AppletTag "rfkill" runRfkill

end Lutils
