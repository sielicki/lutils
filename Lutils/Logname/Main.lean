/- logname utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runLogname : Applet := fieldCommand "logname" "login"

/-- Multicall registration for `logname`. -/
abbrev LognameApplet := AppletTag "logname" runLogname

end Lutils
