-- SPDX-License-Identifier: Apache-2.0
/- logname utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runLogname : Applet := fieldCommand "logname" "login"

/-- Standalone entry point for `logname`. -/
abbrev LognameApplet := AppletTag "logname" runLogname

end Lutils
