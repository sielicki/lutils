-- SPDX-License-Identifier: Apache-2.0
/- groups utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runGroups : Applet := command "groups" fun args => do
  if !args.isEmpty then invalid "only current-user groups are supported"
  let names ← (← groupIds).mapM groupName
  IO.println (" ".intercalate names)

/-- Standalone entry point for `groups`. -/
abbrev GroupsApplet := AppletTag "groups" runGroups

end Lutils
