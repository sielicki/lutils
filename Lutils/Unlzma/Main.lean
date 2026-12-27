-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.FilterCommand

namespace Lutils

def runUnlzma : Applet := Compression.command .lzma .decode

abbrev UnlzmaApplet := AppletTag "unlzma" runUnlzma

end Lutils
