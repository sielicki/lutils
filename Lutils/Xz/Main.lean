-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.FilterCommand

namespace Lutils

def runXz : Applet := Compression.command .xz .decode

abbrev XzApplet := AppletTag "xz" runXz

end Lutils
