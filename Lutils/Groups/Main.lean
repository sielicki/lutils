-- SPDX-License-Identifier: Apache-2.0
/- groups utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runGroups : Applet := command "groups" fun args => do
  if !args.isEmpty then invalid "only current-user groups are supported"
  let mut names := []
  for gid in (← groupIds).splitOn " " do
    if let some n := gid.toNat? then
      names := (← groupName n.toUInt32) :: names
  IO.println (" ".intercalate names.reverse)

/-- Standalone entry point for `groups`. -/
abbrev GroupsApplet := AppletTag "groups" runGroups

end Lutils
