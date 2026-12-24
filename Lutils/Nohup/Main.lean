/- nohup utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runNohup : Applet := command "nohup COMMAND..." (launch "nohup" "")

/-- Multicall registration for `nohup`. -/
abbrev NohupApplet := AppletTag "nohup" runNohup

end Lutils
