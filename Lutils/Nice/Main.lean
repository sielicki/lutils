-- SPDX-License-Identifier: Apache-2.0
/- nice utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

namespace Nice

inductive Plan where
  | current
  | launch (shifted : UInt32) (args : List String)
  deriving DecidableEq

def parse (args : List String) : Except String Plan :=
  match args with
  | [] => .ok .current
  | "-n" :: level :: cmd => do
      let shifted ← parsePriority level
      -- Posix.launch removes exactly one leading "--".
      if cmd = [] ∨ cmd = ["--"] then .error "missing command"
      else .ok (.launch shifted cmd)
  | flag :: _ =>
      if flag.startsWith "-" then .error "expected -n ADJUSTMENT"
      else .ok (.launch 30 args)

/-- An explicit adjustment preserves the launch arguments and encodes the
requested nice increment exactly when a command follows the optional separator. -/
theorem parse_adjustment_iff (level : String) (cmd args : List String) (shifted : UInt32) :
    parse ("-n" :: level :: cmd) = .ok (.launch shifted args) ↔
      (priorityValue? level = some ((shifted.toNat : Int) - 20) ∧ shifted.toNat ≤ 39) ∧
      ¬(cmd = [] ∨ cmd = ["--"]) ∧ cmd = args := by
  rw [← parsePriority_iff]
  simp only [parse]
  cases parsePriority level with
  | error => simp [Bind.bind, Except.bind]
  | ok value =>
    simp only [Bind.bind, Except.bind]
    split <;> simp_all

#guard parse [] = .ok .current
#guard parse ["echo", "-n"] = .ok (.launch 30 ["echo", "-n"])
#guard parse ["-n", "+1", "--", "--", ""] = .ok (.launch 21 ["--", "--", ""])
#guard parse ["-n"] = .error "expected -n ADJUSTMENT"
#guard parse ["-n", "bad"] = .error "expected a priority"
#guard parse ["-n", "20", "--"] = .error "priority out of range"
#guard parse ["-n", "0"] = .error "missing command"
#guard parse ["-n", "0", "--"] = .error "missing command"

end Nice

def runNice : Applet := command "nice [-n ADJUSTMENT] [COMMAND...]" fun args => do
  match ← IO.ofExcept (Nice.parse args) with
  | .current => IO.println (← currentNice)
  | .launch shifted cmd => launch "nice" (toString shifted) cmd

/-- Standalone entry point for `nice`. -/
abbrev NiceApplet := AppletTag "nice" runNice

end Lutils
