import Lutils.Ls.Main

namespace Lutils


/-- Use the existing directory listing engine for the dir option subset. -/
def runDir : Applet := runLs

/-- Multicall registration for `dir`. -/
abbrev DirApplet := AppletTag "dir" runDir

end Lutils
