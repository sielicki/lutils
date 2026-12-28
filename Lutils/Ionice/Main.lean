-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.ProcessId

namespace Lutils
open Linux

@[extern "lu_io_priority"] private opaque ioPriority (pid : UInt32) : IO UInt32

-- Keep the low two class bits and the priority byte. The intervening
-- bits can carry hints and must not change the displayed priority.
private def renderPriority (encoded : Nat) : String :=
  let classShift := 13
  let classMask := 0b11
  let idleClass := 3
  let level := (encoded >>> classShift) &&& classMask
  if level == idleClass then "idle"
  else
    let policy := #["none", "realtime", "best-effort"].getD level "unknown"
    s!"{policy}: prio {encoded.toUInt8}"

#guard renderPriority 0 == "none: prio 0"
#guard renderPriority 0x2007 == "realtime: prio 7"
#guard renderPriority 0x4305 == "best-effort: prio 5"
#guard renderPriority 0x6001 == "idle"

def runIonice : Applet := linuxApplet "ionice [[-p] PID]" fun args => do
  let pid ← match args with
    | [] => pure 0
    | ["-p", id] | [id] => number id
    | _ => usageError
  -- Zero selects the calling process.
  if pid > ProcessId.maxValue then usageError
  IO.println (renderPriority (← ioPriority pid.toUInt32).toNat)
  return exitOk

abbrev IoniceApplet := AppletTag "ionice" runIonice

end Lutils
