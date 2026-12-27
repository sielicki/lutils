-- SPDX-License-Identifier: Apache-2.0
/- hostid utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runHostid : Applet := fieldCommand "hostid" "host"

/-- Standalone entry point for `hostid`. -/
abbrev HostidApplet := AppletTag "hostid" runHostid

end Lutils
