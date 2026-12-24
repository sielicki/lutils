/- whoami utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runWhoami : Applet := fieldCommand "whoami" "user"

/-- Multicall registration for `whoami`. -/
abbrev WhoamiApplet := AppletTag "whoami" runWhoami

end Lutils
