/- who utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runWho : Applet := command "who [FILE]" fun args => do
  for line in ← sessions args false do IO.println line

/-- Multicall registration for `who`. -/
abbrev WhoApplet := AppletTag "who" runWho

end Lutils
