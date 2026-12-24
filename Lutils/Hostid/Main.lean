/- hostid utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runHostid : Applet := fieldCommand "hostid" "host"

/-- Multicall registration for `hostid`. -/
abbrev HostidApplet := AppletTag "hostid" runHostid

end Lutils
