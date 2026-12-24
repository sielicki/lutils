import Lutils.Shared.Linux
import Lutils.Shared.LinuxMatch

namespace Lutils

open Linux

def runPidwait : Applet := linuxApplet "pidwait NAME | -F PIDFILE" fun args => do
  let targets ← match args with
    | ["-F", path] | ["--pidfile", path] => do
        let pid ← number (← textAt path)
        if pid == (← IO.Process.getPID).toNat then usageError
        pure [pid]
    | [name] => do
        if name.startsWith "-" then usageError
        pure ((← matchingNames [name]).map (·.pid))
    | _ => usageError
  let mut pending := #[]
  for pid in targets do
    if let some start ← liveStart? pid then pending := pending.push (pid, start)
  if pending.isEmpty then return exitFail
  for (pid, start) in pending do
    while (← liveStart? pid) == some start do IO.sleep 50
  return exitOk

abbrev PidwaitApplet := AppletTag "pidwait" runPidwait

end Lutils
