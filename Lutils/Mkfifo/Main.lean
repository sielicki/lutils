-- SPDX-License-Identifier: Apache-2.0
/- mkfifo utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runMkfifo : Applet := command "mkfifo NAME..." fun args => forPaths args makeFifo

/-- Standalone entry point for `mkfifo`. -/
abbrev MkfifoApplet := AppletTag "mkfifo" runMkfifo

end Lutils
