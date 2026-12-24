/- kill utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runKill : Applet := command "kill [-s SIGNAL | -SIGNAL] PID..." signalArgs

/-- Multicall registration for `kill`. -/
abbrev KillApplet := AppletTag "kill" runKill

end Lutils
