-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.FilterCommand

namespace Lutils

def runUnxz : Applet := Compression.command .xz .decode

abbrev UnxzApplet := AppletTag "unxz" runUnxz

end Lutils
