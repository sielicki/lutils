-- SPDX-License-Identifier: Apache-2.0
/- Tail utility implementation. -/
import Lutils.Shared.HeadTail

namespace Lutils

/-- `tail`: output the last part of files (without `-f` for now). -/
def runTail : Applet := runHeadTail .tail

/-- Standalone entry point for `tail`. -/
abbrev TailApplet := AppletTag "tail" runTail

end Lutils
