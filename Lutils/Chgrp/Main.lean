-- SPDX-License-Identifier: Apache-2.0
/- chgrp utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runChgrp : Applet := command "chgrp GROUP FILE..." fun args => do
  let group :: paths := args | invalid "missing group"
  if group.isEmpty then invalid "missing group"
  forPaths paths fun path => setOwner path "" group

/-- Standalone entry point for `chgrp`. -/
abbrev ChgrpApplet := AppletTag "chgrp" runChgrp

end Lutils
