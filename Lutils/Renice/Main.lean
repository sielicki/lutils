/- renice utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runRenice : Applet := command "renice [-n] PRIORITY [-p] PID..." fun args => do
  let rest := if args.head? == some "-n" then args.drop 1 else args
  let level :: ids := rest | invalid "missing priority"
  let pids := if ids.head? == some "-p" then ids.drop 1 else ids
  if pids.isEmpty then invalid "missing process ID"
  let shifted ← priority level
  let targets ← pids.mapM processId
  for pid in targets do setPriority pid shifted

/-- Multicall registration for `renice`. -/
abbrev ReniceApplet := AppletTag "renice" runRenice

end Lutils
