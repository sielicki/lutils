-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.FilterCommand

namespace Lutils

def runLzcat : Applet := Compression.command .lzma .cat

abbrev LzcatApplet := AppletTag "lzcat" runLzcat

end Lutils
