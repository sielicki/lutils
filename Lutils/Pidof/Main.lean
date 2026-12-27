-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.LinuxMatch

namespace Lutils

open Linux

private def pidofOptions (args : List String) (single : Bool) (omitted : List Nat) :
    IO (Bool × List Nat × List String) := do
  match args with
  | "-s" :: rest => pidofOptions rest true omitted
  | "-o" :: ids :: rest =>
    let pids ← (ids.splitOn ",").mapM number
    pidofOptions rest single (pids ++ omitted)
  | names =>
    if names.isEmpty || names.any (·.startsWith "-") then usageError
    return (single, omitted, names)

/-- `pidof [-s] [-o PID[,PID...]] NAME...` omits listed PIDs before selecting a single match. -/
def runPidof : Applet := linuxApplet "pidof [-s] [-o PID[,PID...]] NAME..." fun args => do
  let (single, omitted, names) ← pidofOptions args false []
  let matchesFound := (← matchingNames names).filter (fun row => !omitted.contains row.pid)
  if matchesFound.isEmpty then return exitFail
  let ids := matchesFound.reverse.map (fun row => toString row.pid)
  IO.println (" ".intercalate (if single then ids.take 1 else ids))
  return exitOk

abbrev PidofApplet := AppletTag "pidof" runPidof

end Lutils
