-- SPDX-License-Identifier: Apache-2.0
/- Usage: snice [+PRIORITY] [-n|--no-action] -p PID | snice -l | snice --list -/
import Lutils.Shared.Posix
import Lutils.Skill.Main

namespace Lutils

open Posix

namespace Snice

inductive Plan where
  | preview (pid : UInt32)
  | change (pid shifted : UInt32)
  deriving DecidableEq

def plan (preview : Bool) (raw level : String) : Except String Plan := do
  let pid ← parseProcessId raw
  let shifted ← parsePriority level
  return if preview then .preview pid else .change pid shifted

/-- Preview checks both operands and either targets the same PID as a change
or reports the same error. -/
theorem preview_change (raw level : String) :
    (∃ pid shifted, plan true raw level = .ok (.preview pid) ∧
      plan false raw level = .ok (.change pid shifted)) ∨
    (∃ err, plan true raw level = .error err ∧ plan false raw level = .error err) := by
  unfold plan
  cases parseProcessId raw with
  | error err => exact .inr ⟨err, rfl, rfl⟩
  | ok pid =>
    cases parsePriority level with
    | error err => exact .inr ⟨err, rfl, rfl⟩
    | ok shifted => exact .inl ⟨pid, shifted, rfl, rfl⟩

def parsePriorityArgs (args : List String) : Except String Plan :=
  match args with
  | [level, "-n", "-p", pid]
  | [level, "--no-action", "-p", pid] => plan true pid level
  | ["-n", "-p", pid]
  | ["--no-action", "-p", pid] => plan true pid "4"
  | [level, "-p", pid] => plan false pid level
  | ["-p", pid] => plan false pid "4"
  | _ => .error "expected [+PRIORITY] [-n|--no-action] -p PID, -l or --list"

#guard parsePriorityArgs ["-p", "17"] = .ok (.change 17 24)
#guard parsePriorityArgs ["-20", "-p", "17"] = .ok (.change 17 0)
#guard parsePriorityArgs ["-n", "-p", "17"] = .ok (.preview 17)
#guard parsePriorityArgs ["+19", "--no-action", "-p", "17"] = .ok (.preview 17)
#guard parsePriorityArgs ["+20", "-n", "-p", "17"] = .error "priority out of range"
#guard parsePriorityArgs ["+20", "-n", "-p", "0"] = .error "invalid PID"
#guard parsePriorityArgs ["bad", "-p", "bad"] = .error "expected a positive PID"

end Snice

private def snicePriority (args : List String) : IO Unit := do
  match ← IO.ofExcept (Snice.parsePriorityArgs args) with
  | .preview pid =>
    -- Signal zero checks the target without delivering a signal.
    sendSignal pid 0
    IO.println pid
  | .change pid shifted => setPriority pid shifted

def runSnice : Applet := fun prog args =>
  match args with
  | ["-l"] | ["--list"] => runSkill prog ["-l"]
  | _ =>
      command "snice [+PRIORITY] [-n|--no-action] -p PID | snice -l | snice --list"
        snicePriority prog args

/-- Standalone entry point for `snice`. -/
abbrev SniceApplet := AppletTag "snice" runSnice

end Lutils
