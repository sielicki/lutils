-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.FilterCommand

namespace Lutils

def runGunzip : Applet := Compression.command .gzip .decode

abbrev GunzipApplet := AppletTag "gunzip" runGunzip

end Lutils
