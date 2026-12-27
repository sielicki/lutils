-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.BaseCommand

namespace Lutils

/-- Encode or decode one of the `basenc` alphabets. -/
def runBasenc : Applet := BaseCommand.run none

/-- Standalone entry point for `basenc`. -/
abbrev BasencApplet := AppletTag "basenc" runBasenc

end Lutils
