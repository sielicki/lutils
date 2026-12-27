-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils
open Linux

@[extern "lu_io_priority"] private opaque ioPriority (pid : UInt32) : IO UInt32

def runIonice : Applet := linuxApplet "ionice [[-p] PID]" fun args => do
  let pid ← match args with
    | [] => pure 0
    | ["-p", id] | [id] => number id
    | _ => usageError
  if pid > 2147483647 then usageError
  let priority := (← ioPriority pid.toUInt32).toNat
  let level := (priority / 8192) % 4
  if level == 3 then IO.println "idle"
  else
    let policy := #["none", "realtime", "best-effort"].getD level "unknown"
    IO.println s!"{policy}: prio {priority % 256}"
  return exitOk

abbrev IoniceApplet := AppletTag "ionice" runIonice

end Lutils
