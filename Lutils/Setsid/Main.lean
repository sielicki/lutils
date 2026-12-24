/- setsid utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runSetsid : Applet := command "setsid COMMAND..." (launch "setsid" "")

/-- Multicall registration for `setsid`. -/
abbrev SetsidApplet := AppletTag "setsid" runSetsid

end Lutils
