-- SPDX-License-Identifier: Apache-2.0
/- Head utility implementation. -/
import Lutils.Shared.HeadTail

namespace Lutils

/-- `head`: output the first part of files. -/
def runHead : Applet := runHeadTail .head

/-- Standalone entry point for `head`. -/
abbrev HeadApplet := AppletTag "head" runHead

end Lutils
