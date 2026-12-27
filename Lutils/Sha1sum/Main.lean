-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Checksum

namespace Lutils

/-- Print or verify SHA-1 checksums. -/
def runSha1sum : Applet := Checksum.run .sha1

/-- Standalone entry point for `sha1sum`. -/
abbrev Sha1sumApplet := AppletTag "sha1sum" runSha1sum

end Lutils
