-- SPDX-License-Identifier: Apache-2.0
import Lutils.Rfkill.Query
import Lutils.Shared.Linux
import Lutils.Shared.TextApplet

namespace Lutils

def runRfkill : Applet :=
  TextApplet.run "rfkill [--sysroot DIR] list [ID|TYPE]" fun args => do
    let query ← IO.ofExcept (Rfkill.parseQuery args)
    let entries ← Linux.entries query.base.toString
    for i in query.selection.indices entries do
      let dir := query.base / s!"rfkill{i}"
      let kind ← Linux.textAt (dir / "type").toString
      unless query.selection.accepts kind do continue
      let name ← Linux.textAt (dir / "name").toString
      let soft ← Linux.textAt (dir / "soft").toString
      let hard ← Linux.textAt (dir / "hard").toString
      IO.println (← IO.ofExcept (Rfkill.report dir i name kind soft hard))
    return exitOk

abbrev RfkillApplet := AppletTag "rfkill" runRfkill

end Lutils
