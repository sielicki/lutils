-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.FilterCommand

namespace Lutils

def runZcat : Applet := Compression.command .gzip .cat

abbrev ZcatApplet := AppletTag "zcat" runZcat

end Lutils
