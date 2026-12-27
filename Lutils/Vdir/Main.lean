-- SPDX-License-Identifier: Apache-2.0
import Lutils.Ls.Main

namespace Lutils

def runVdir : Applet := Ls.run .compact

/-- Standalone entry point for `vdir`. -/
abbrev VdirApplet := AppletTag "vdir" runVdir

end Lutils
