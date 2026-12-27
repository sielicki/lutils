-- SPDX-License-Identifier: Apache-2.0
/- nohup utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runNohup : Applet := command "nohup COMMAND..." (launch "nohup" "")

/-- Standalone entry point for `nohup`. -/
abbrev NohupApplet := AppletTag "nohup" runNohup

end Lutils
