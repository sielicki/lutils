-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.FilterCommand

namespace Lutils

def runGzip : Applet := Compression.command .gzip .encode

abbrev GzipApplet := AppletTag "gzip" runGzip

end Lutils
