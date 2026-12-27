-- SPDX-License-Identifier: Apache-2.0
/- Usage: skill [-SIGNAL] -p PID | skill -l | skill --list -/
import Batteries.Data.Except
import Lutils.Shared.Posix
import Lutils.Shared.Signals

namespace Lutils

open Posix

namespace Skill

inductive Request where
  | list
  | send (pid sig : UInt32)
  deriving DecidableEq

private def target (signal raw : String) : Except String Request := do
  let sig ← parseSignalNumber signal
  let pid ← parseProcessId raw
  .ok (.send pid sig)

private theorem target_iff (signal raw : String) (pid sig : UInt32) :
    target signal raw = .ok (.send pid sig) ↔
      (raw.toNat? = some pid.toNat ∧ 0 < pid.toNat ∧ pid.toNat ≤ 2147483647) ∧
      (signalCode? signal = some sig.toNat ∧ sig.toNat ≤ 64) := by
  rw [← parseProcessId_iff, ← parseSignalNumber_iff]
  unfold target
  cases parseSignalNumber signal <;> cases parseProcessId raw <;>
    simp [Bind.bind, Except.bind]

def parse (args : List String) : Except String Request :=
  match args with
  | ["-l"] | ["--list"] => .ok .list
  | [flag, "-p", raw] =>
    if flag.startsWith "-" then target (flag.drop 1).copy raw
    else .error "expected -SIGNAL"
  | ["-p", raw] => target "TERM" raw
  | _ => .error "expected [-SIGNAL] -p PID, -l or --list"

/-- A successful send selects one positive signed PID and an in-range signal. -/
theorem parse_send_bounds (args : List String) (pid sig : UInt32)
    (h : parse args = .ok (.send pid sig)) :
    (0 < pid.toNat ∧ pid.toNat ≤ 2147483647) ∧ sig.toNat ≤ 64 := by
  have safe (signal raw : String) (ok : target signal raw = .ok (.send pid sig)) :=
    let valid := (target_iff signal raw pid sig).mp ok
    And.intro valid.1.2 valid.2.2
  unfold parse at h
  repeat' split at h
  all_goals first | exact safe _ _ h | cases h

def listing : List String :=
  [" ".intercalate (Signals.skillNames.take 16), " ".intercalate (Signals.skillNames.drop 16)]

#guard parse ["-l"] = .ok .list
#guard parse ["--list"] = .ok .list
#guard parse ["-p", "42"] = .ok (.send 42 15)
#guard parse ["-sigint", "-p", "7"] = .ok (.send 7 2)
#guard parse ["-0", "-p", "1"] = .ok (.send 1 0)
#guard parse ["-64", "-p", "2147483647"] = .ok (.send 2147483647 64)
#guard parse ["-p", "--list"] = .error "expected a positive PID"
#guard parse ["-0", "-p", "0"] = .error "invalid PID"
#guard parse ["-0", "-p", "2147483648"] = .error "invalid PID"
#guard parse ["-65", "-p", "bad"] = .error "unknown signal"
#guard parse ["TERM", "-p", "bad"] = .error "expected -SIGNAL"
#guard parse ["-p", "1", "2"] = .error "expected [-SIGNAL] -p PID, -l or --list"

end Skill

def runSkill : Applet := command "skill [-SIGNAL] -p PID | skill -l | skill --list" fun args => do
  match ← IO.ofExcept (Skill.parse args) with
  | .list => for line in Skill.listing do IO.println line
  | .send pid sig => sendSignal pid sig

/-- Standalone entry point for `skill`. -/
abbrev SkillApplet := AppletTag "skill" runSkill

end Lutils
