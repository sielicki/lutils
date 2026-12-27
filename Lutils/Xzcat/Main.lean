-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.FilterCommand

namespace Lutils

def runXzcat : Applet := Compression.command .xz .cat

abbrev XzcatApplet := AppletTag "xzcat" runXzcat

end Lutils
