-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.LineEndings

namespace Lutils

def runUnix2dos : Applet := LineEndings.command .dos

/-- Standalone entry point for `unix2dos`. -/
abbrev Unix2dosApplet := AppletTag "unix2dos" runUnix2dos

end Lutils
