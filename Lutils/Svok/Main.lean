-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils

@[extern "lu_service_ok"] private opaque checkSupervisor (path : @& String) : IO Bool

private def exitNotRunning : UInt32 := 100
private def exitTemporaryFailure : UInt32 := 111

private def supervisorStatus : Except IO.Error Bool → UInt32
  | .ok true => exitOk
  | .ok false => exitNotRunning
  | .error _ => exitTemporaryFailure

#guard supervisorStatus (.ok true) == 0
#guard supervisorStatus (.ok false) == 100
#guard supervisorStatus (.error (.userError "permission denied")) == 111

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
    return exitTemporaryFailure
  let result ← (checkSupervisor (dir / "supervise" / "ok").toString).toBaseIO
  if let .error e := result then reportFileError prog service e
  return supervisorStatus result

abbrev SvokApplet := AppletTag "svok" runSvok

end Lutils
