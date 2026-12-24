import Lutils.Shared.Common

namespace Lutils


/-- Refuse login regardless of the supplied shell arguments. -/
def runNologin : Applet := fun _ _ => do
  IO.println "This account is currently not available."
  return exitFail

/-- Multicall registration for `nologin`. -/
abbrev NologinApplet := AppletTag "nologin" runNologin

end Lutils
