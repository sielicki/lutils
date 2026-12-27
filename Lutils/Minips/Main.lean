-- SPDX-License-Identifier: Apache-2.0
import Lutils.Ps.Main

namespace Lutils

/-- BusyBox provides minips as an alias for ps. -/
def runMinips : Applet := runPs

abbrev MinipsApplet := AppletTag "minips" runMinips

end Lutils
