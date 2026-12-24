/- mkfifo utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runMkfifo : Applet := command "mkfifo NAME..." fun args => forPaths args makeFifo

/-- Multicall registration for `mkfifo`. -/
abbrev MkfifoApplet := AppletTag "mkfifo" runMkfifo

end Lutils
