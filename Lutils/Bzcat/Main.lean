-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.FilterCommand

namespace Lutils

def runBzcat : Applet := Compression.command .bzip2 .cat

abbrev BzcatApplet := AppletTag "bzcat" runBzcat

end Lutils
