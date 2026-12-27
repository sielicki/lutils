-- SPDX-License-Identifier: Apache-2.0
/- renice [-n | --priority] PRIORITY [-p | --pid] PID...
   Set an absolute nice value after validating every process ID. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

namespace Renice

def parseTargets (pids : List String) : Except String (List UInt32) :=
  pids.mapM fun raw =>
    match Posix.parseProcessId raw with
    | .ok pid => .ok pid
    | .error _ => .error s!"bad process ID value: {raw}"

/-- Success accounts for every operand, in order and with duplicates preserved. -/
theorem parseTargets_exact (pids : List String) (targets : List UInt32)
    (h : parseTargets pids = .ok targets) :
    pids.map Posix.parseProcessId = targets.map Except.ok := by
  induction pids generalizing targets with
  | nil => cases h; rfl
  | cons raw pids ih =>
    rw [parseTargets, List.mapM_cons, ← parseTargets] at h
    cases head : Posix.parseProcessId raw <;> cases tail : parseTargets pids <;>
      simp only [head, tail] at h <;> cases h
    simp [head, ih _ tail]

private def hint := "Try 'renice --help' for more information."

def parse (args : List String) : Except String (UInt32 × List UInt32) := do
  let rest := match args with
    | "-n" :: tail | "--priority" :: tail => tail
    | _ => args
  let level :: ids := rest | throw s!"not enough arguments\n{hint}"
  let pids := match ids with
    | "-p" :: tail | "--pid" :: tail => tail
    | _ => ids
  if pids.isEmpty then throw s!"not enough arguments\n{hint}"
  let badPriority := s!"invalid priority '{level}'\n{hint}"
  if level.startsWith "+-" then throw badPriority
  let .ok shifted := Posix.parsePriority level | throw badPriority
  return (shifted, ← parseTargets pids)

#guard parse ["-n", "+1", "-p", "7", "2", "7"] = .ok (21, [7, 2, 7])
#guard parse ["--priority", "-20", "--pid", "1"] = .ok (0, [1])
#guard parse [] = .error "not enough arguments\nTry 'renice --help' for more information."
#guard parse ["bad", "--pid"] = .error s!"not enough arguments\n{hint}"
#guard parse ["+-0", "1"] = .error s!"invalid priority '+-0'\n{hint}"
#guard parse ["20", "0"] = .error s!"invalid priority '20'\n{hint}"
#guard parse ["1", "7", "0", "bad"] = .error "bad process ID value: 0"
#guard parse ["1", "7", "bad"] = .error "bad process ID value: bad"

end Renice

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
  let (shifted, targets) ← IO.ofExcept (Renice.parse args)
  for pid in targets do reniceProcess pid shifted

/-- Standalone entry point for `renice`. -/
abbrev ReniceApplet := AppletTag "renice" runRenice

end Lutils
