-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

@[extern "lu_find_access"] private opaque whichAccess (path : @& String) (mode : UInt8) : IO Bool

private def executableFile (name : String) : IO Bool := do
  unless ← whichAccess name 1 do return false
  let .ok info ← (System.FilePath.mk name).metadata.toBaseIO | return false
  return info.type == .file

def runWhich : Applet := TextApplet.run "which [-a] NAME..." fun args => do
  let opts ← TextApplet.parse args ["-a"] []
  if opts.operands.isEmpty then throw (IO.userError "missing command name")
  let path := (← IO.getEnv "PATH").getD "/sbin:/usr/sbin:/bin:/usr/bin"
  let mut code := exitOk
  for name in opts.operands do
    -- A slash bypasses PATH. Empty PATH entries name the current directory.
    let dirs := if name.contains '/' then [""] else path.splitOn ":"
    let mut found := false
    for dir in dirs do
      let candidate := if dir.isEmpty then name else dir ++ "/" ++ name
      if ← executableFile candidate then
        IO.println candidate
        found := true
        if !opts.has "-a" then break
    if !found then code := exitFail
  return code

abbrev WhichApplet := AppletTag "which" runWhich

end Lutils
