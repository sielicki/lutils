-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.FilterCommand

namespace Lutils

def runBzip2 : Applet := Compression.command .bzip2 .encode

abbrev Bzip2Applet := AppletTag "bzip2" runBzip2

end Lutils
