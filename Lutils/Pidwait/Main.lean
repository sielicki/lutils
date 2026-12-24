import Lutils.Shared.Linux
import Lutils.Shared.LinuxMatch

namespace Lutils

open Linux

/-- Wait for all processes with a literal comm name (optionally marked exact)
or for the single PID read from a file. -/
def runPidwait : Applet := linuxApplet "pidwait [-x|--exact] NAME | (-F|--pidfile) PIDFILE" fun args => do
  let targets ← match args with
    | ["-F", path] | ["--pidfile", path] => do
        let pid ← number (← textAt path)
        if pid == (← IO.Process.getPID).toNat then usageError
        pure [pid]
    | [name] | ["-x", name] | ["--exact", name] => do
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
