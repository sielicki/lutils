-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Checksum

namespace Lutils

/-- Print or verify SHA-512 checksums. -/
def runSha512sum : Applet := Checksum.run .sha512

/-- Standalone entry point for `sha512sum`. -/
abbrev Sha512sumApplet := AppletTag "sha512sum" runSha512sum

end Lutils
