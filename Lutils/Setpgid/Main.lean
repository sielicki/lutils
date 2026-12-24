/- setpgid utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runSetpgid : Applet := command "setpgid COMMAND..." (launch "setpgid" "")

/-- Multicall registration for `setpgid`. -/
abbrev SetpgidApplet := AppletTag "setpgid" runSetpgid

end Lutils
