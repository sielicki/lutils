-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.FilterCommand

namespace Lutils

def runLzop : Applet := Compression.command .lzop .encode

abbrev LzopApplet := AppletTag "lzop" runLzop

end Lutils
