-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils

@[extern "lu_service_ok"] private opaque checkSupervisor (path : @& String) : IO UInt32

def runSvok : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "svok SERVICE" args then return code
  let [service] := args | do
    reportError prog "expected one service directory"
    return exitUsage
  let dir : System.FilePath :=
    if service.startsWith "/" || service.startsWith "." || service.endsWith "/" then service
    else System.FilePath.mk ("/var/service/" ++ service)
  unless ← dir.isDir do
    reportError prog s!"cannot access {dir}"
    return 111
  try
    checkSupervisor (dir / "supervise" / "ok").toString
  catch e =>
    reportFileError prog service e
    return 111

abbrev SvokApplet := AppletTag "svok" runSvok

end Lutils
