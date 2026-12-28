-- SPDX-License-Identifier: Apache-2.0

namespace Lutils.Signals

-- Linux real-time endpoints displayed by kill. Only the standard
-- names and their aliases below are accepted as spelling alternatives.
def realtimeMin : Nat := 34
def maxNumber : Nat := 64

/-- Remove a single SIG prefix from a normalized operand. -/
def withoutPrefix (name : String) : String :=
  match name.dropPrefix? "SIG" with
  | some rest => rest.copy
  | none => name

-- An alias shares its entry's number. Adding one cannot renumber later signals.
declare_syntax_cat signalEntry
syntax str ("|" str)? : signalEntry

local macro "signals%[" entries:signalEntry,+ "]" : term => do
  let mut seen : Array String := #[]
  let mut rows : Array (Lean.TSyntax `term) := #[]
  for entry in entries.getElems do
    let `(signalEntry| $name:str $[| $alias:str]?) := entry
      | Lean.Macro.throwUnsupported
    for literal in name :: alias.toList do
      let key := literal.getString
      unless key.toList.head?.any Char.isUpper && !key.startsWith "SIG" &&
          key.toList.all (fun c => c.isUpper || c.isDigit) do
        Lean.Macro.throwErrorAt literal "expected an uppercase signal name without SIG"
      if seen.contains key then
        Lean.Macro.throwErrorAt literal s!"duplicate signal name '{key}'"
      seen := seen.push key
    let aliases := alias.toArray
    rows := rows.push (← `(($name:str, [$aliases,*])))
  `([$rows,*])

/-- error: duplicate signal name 'IOT' -/
#guard_msgs in
example : List (String × List String) := signals%["ABRT" | "IOT", "IOT"]

/-- error: expected an uppercase signal name without SIG -/
#guard_msgs in
example : List (String × List String) := signals%["SIGTERM"]

/-- Standard Linux signals in x86-64 and arm64 number order, starting at 1. -/
private def entries : List (String × List String) := signals%[
  "HUP", "INT", "QUIT", "ILL", "TRAP", "ABRT" | "IOT", "BUS", "FPE", "KILL", "USR1",
  "SEGV", "USR2", "PIPE", "ALRM", "TERM", "STKFLT", "CHLD" | "CLD", "CONT", "STOP",
  "TSTP", "TTIN", "TTOU", "URG", "XCPU", "XFSZ", "VTALRM", "PROF", "WINCH",
  "IO" | "POLL", "PWR", "SYS"]

def names : List String := entries.map Prod.fst

/-- The list printed by skill prefers POLL for signal 29. -/
def skillNames : List String := names.map fun name => if name == "IO" then "POLL" else name

def table : List (String × Nat) :=
  entries.zipIdx.flatMap fun ((name, aliases), i) =>
    (name :: aliases).map fun key => (key, i + 1)

theorem table_bounds : ∀ e ∈ table, 0 < e.2 ∧ e.2 ≤ names.length := by decide

#guard names.length == 31 && names[28]? == some "IO" && skillNames[28]? == some "POLL"
#guard table.lookup "POLL" == some 29 && table.lookup "PWR" == some 30
#guard table.lookup "IOT" == some 6 && table.lookup "CLD" == some 17

end Lutils.Signals
