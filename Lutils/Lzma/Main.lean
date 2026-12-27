-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.FilterCommand

namespace Lutils

def runLzma : Applet := Compression.command .lzma .decode

abbrev LzmaApplet := AppletTag "lzma" runLzma

end Lutils
