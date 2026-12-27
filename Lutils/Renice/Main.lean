-- SPDX-License-Identifier: Apache-2.0
/- renice [-n | --priority] PRIORITY [-p | --pid] PID...
   Set an absolute nice value after validating every process ID. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

@[extern "lu_renice_get_priority"] private opaque reniceGetPriority (pid : UInt32) : IO String

private def reniceProcess (pid shifted : UInt32) : IO Unit := do
  let target := s!"{pid} (process ID)"
  let readPriority : IO String := do
    try reniceGetPriority pid
    catch e => invalid s!"failed to get priority for {target}: {describeError e}"
  let old ← readPriority
  try setPriority pid shifted
  catch e => invalid s!"failed to set priority for {target}: {describeError e}"
  let current ← readPriority
  IO.println s!"{target} old priority {old}, new priority {current}"

def runRenice : Applet := command "renice [-n | --priority] PRIORITY [-p | --pid] PID..." fun args => do
  let rest := match args with
    | "-n" :: tail | "--priority" :: tail => tail
    | _ => args
  let hint := "Try 'renice --help' for more information."
  let level :: ids := rest | invalid s!"not enough arguments\n{hint}"
  let pids := match ids with
    | "-p" :: tail | "--pid" :: tail => tail
    | _ => ids
  if pids.isEmpty then invalid s!"not enough arguments\n{hint}"
  let badPriority := s!"invalid priority '{level}'\n{hint}"
  if level.startsWith "+-" then invalid badPriority
  let shifted ← try priority level catch _ => invalid badPriority
  let targets ← pids.mapM fun raw => do
    try processId raw
    catch _ => invalid s!"bad process ID value: {raw}"
  for pid in targets do reniceProcess pid shifted

/-- Standalone entry point for `renice`. -/
abbrev ReniceApplet := AppletTag "renice" runRenice

end Lutils
