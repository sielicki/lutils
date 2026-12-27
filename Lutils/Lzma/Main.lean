-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.FilterCommand

namespace Lutils

def runLzma : Applet := Compression.command .lzma .encode

abbrev LzmaApplet := AppletTag "lzma" runLzma

end Lutils
