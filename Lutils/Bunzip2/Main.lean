-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.FilterCommand

namespace Lutils

def runBunzip2 : Applet := Compression.command .bzip2 .decode

abbrev Bunzip2Applet := AppletTag "bunzip2" runBunzip2

end Lutils
