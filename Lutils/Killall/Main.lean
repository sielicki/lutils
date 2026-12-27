-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.NamedSignal

namespace Lutils
open Posix

namespace Killall

structure Plan where
  quiet : Bool
  signal : UInt32
  names : List String
  deriving DecidableEq

def checkedPlan (quiet : Bool) (sig : String) (literal : Bool) (names : List String) :
    Except String Plan := do
  let number ← parseSignalNumber sig
  if names.isEmpty then .error "missing process name"
  else if names.all (fun name => name != "" && (literal || !name.startsWith "-")) then
    .ok ⟨quiet, number, names.eraseDups⟩
  else .error "invalid process name"

/-- Every original name must pass validation before the deduplicated targets can be used. -/
theorem checkedPlan_iff (quiet : Bool) (sig : String) (literal : Bool) (names : List String)
    (plan : Plan) :
    checkedPlan quiet sig literal names = .ok plan ↔
      names ≠ [] ∧
      (∀ name ∈ names, name ≠ "" ∧ (literal = true ∨ name.startsWith "-" = false)) ∧
      quiet = plan.quiet ∧
      (signalCode? sig = some plan.signal.toNat ∧ plan.signal.toNat ≤ 64) ∧
      names.eraseDups = plan.names := by
  rw [← parseSignalNumber_iff]
  cases plan
  unfold checkedPlan
  cases parseSignalNumber sig with
  | error => simp [Bind.bind, Except.bind]
  | ok =>
    simp only [Bind.bind, Except.bind]
    split
    · simp_all
    · split
      · simp_all
      next rejected =>
        constructor
        · intro h
          contradiction
        · rintro ⟨_, valid, _⟩
          exact (rejected (by simpa using valid)).elim

def parse (args : List String) : Except String Plan :=
  let quiet := args.head? == some "-q"
  let args := if quiet then args.drop 1 else args
  let (sig, rest) := match args with
    | arg :: more =>
      if arg.startsWith "-" && arg != "--" then ((arg.drop 1).copy, more)
      else ("TERM", args)
    | [] => ("TERM", [])
  let literal := rest.head? == some "--"
  checkedPlan quiet sig literal (if literal then rest.drop 1 else rest)

#guard parse ["b", "a", "b", "c"] = .ok ⟨false, 15, ["b", "a", "c"]⟩
#guard parse ["-q", "-sigint", "--", "-q", "--"] = .ok ⟨true, 2, ["-q", "--"]⟩
#guard parse ["-0", "worker", "-q"] = .error "invalid process name"
#guard parse ["--", "worker", ""] = .error "invalid process name"
#guard parse ["-q", "-0", "--"] = .error "missing process name"
#guard parse ["-65"] = .error "unknown signal"

end Killall

/-- Match literal Linux comm names. Validate every operand before acting. -/
def runKillall : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "killall [-q] [-SIGNAL] [--] NAME..." (args.take 1) then
    return code
  try
    let plan ← IO.ofExcept (Killall.parse args)
    let mut failed := 0
    for name in plan.names do
      if (← signalByName name plan.signal) == 0 then
        unless plan.quiet do reportError prog s!"{name}: no process killed"
        failed := failed + 1
    return (min 255 failed).toUInt32
  catch e =>
    reportError prog (describeError e)
    return exitFail

abbrev KillallApplet := AppletTag "killall" runKillall

end Lutils
