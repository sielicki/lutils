-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.LineEndings

namespace Lutils

def runDos2unix : Applet := LineEndings.command .unix

/-- Standalone entry point for `dos2unix`. -/
abbrev Dos2unixApplet := AppletTag "dos2unix" runDos2unix

end Lutils
