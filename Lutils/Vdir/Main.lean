import Lutils.Ls.Main

namespace Lutils


/-- Use the ls engine for the explicit short listing form of vdir. -/
def runVdir : Applet := runLs

/-- Multicall registration for `vdir`. -/
abbrev VdirApplet := AppletTag "vdir" runVdir

end Lutils
