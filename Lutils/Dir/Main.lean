-- SPDX-License-Identifier: Apache-2.0
import Lutils.Ls.Main

namespace Lutils

def runDir : Applet := Ls.run .columns

/-- Standalone entry point for `dir`. -/
abbrev DirApplet := AppletTag "dir" runDir

end Lutils
