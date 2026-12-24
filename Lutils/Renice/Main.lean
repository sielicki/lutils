/- renice [-n | --priority] PRIORITY [-p | --pid] PID...
   Set an absolute nice value after validating every process ID. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runRenice : Applet := command "renice [-n | --priority] PRIORITY [-p | --pid] PID..." fun args => do
  let rest := match args with
    | "-n" :: tail | "--priority" :: tail => tail
    | _ => args
  let level :: ids := rest | invalid "missing priority"
  let pids := match ids with
    | "-p" :: tail | "--pid" :: tail => tail
    | _ => ids
  if pids.isEmpty then invalid "missing process ID"
  let shifted ← priority level
  let targets ← pids.mapM processId
  for pid in targets do setPriority pid shifted

/-- Multicall registration for `renice`. -/
abbrev ReniceApplet := AppletTag "renice" runRenice

end Lutils
