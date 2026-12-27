-- SPDX-License-Identifier: Apache-2.0
/- pkill utility. -/
import Lutils.Shared.NamedSignal

namespace Lutils

open Posix

namespace Pkill

structure Plan where
  signal : UInt32
  name : String
  deriving DecidableEq

private def longNameError :=
  "pattern that searches for process name longer than 15 characters " ++
  "will result in zero matches\nTry `pkill -f' option to match against the complete command line."

/-- Pattern characters affect only the early length diagnostic. -/
def hasPatternChar (name : String) : Bool :=
  name.toList.any (fun c => ".^$*+?()[]{}|\\".contains c)

def select (signal : UInt32) (exactName : Bool) (name : String) : Except String Plan :=
  if name = "" then .error "empty name"
  else if 15 < name.utf8ByteSize ∧ hasPatternChar name = false then .error longNameError
  else if exactName then .ok ⟨signal, name⟩
  else .error "expected an optional signal followed by -x or --exact and a name"

/-- Only explicit exact matches pass. Even names exempt from the 15-byte
check reach the literal matcher unchanged. -/
theorem select_iff (signal : UInt32) (exactName : Bool) (name : String) (plan : Plan) :
    select signal exactName name = .ok plan ↔
      exactName = true ∧ name ≠ "" ∧ (name.utf8ByteSize ≤ 15 ∨ hasPatternChar name = true) ∧
      (⟨signal, name⟩ : Plan) = plan := by
  by_cases empty : name = ""
  · simp [select, empty]
  by_cases long : 15 < name.utf8ByteSize
  · cases exactName <;> cases metaChar : hasPatternChar name <;>
      simp [select, empty, long, Nat.not_le.mpr long, metaChar]
  · cases exactName <;> simp [select, empty, long, Nat.le_of_not_lt long]

def parse (args : List String) : Except String Plan := do
  let (signal, selectors) := match args with
    | "--signal" :: sig :: rest => (sig, rest)
    | opt :: rest =>
        if opt.startsWith "--signal=" then
          ((opt.drop "--signal=".length).copy, rest)
        else if opt.startsWith "-" && !["-x", "--exact", "--"].contains opt then
          ((opt.drop 1).copy, rest)
        else ("TERM", args)
    | [] => ("TERM", [])
  let sig ← parseSignalNumber signal
  let (exactName, operands) := match selectors with
    | "-x" :: rest | "--exact" :: rest => (true, rest)
    | _ => (false, selectors)
  let name ← match operands with
    | ["--", name] => pure name
    | [] | ["--"] => throw "missing name"
    | [name] =>
        if name.startsWith "-" && name != "-" then throw "use -- before an option-like name"
        pure name
    | _ => throw "expected a single name"
  select sig exactName name

#guard parse ["-x", "1234567890123é"] = .ok ⟨15, "1234567890123é"⟩
#guard parse ["12345678901234é"] = .error longNameError
#guard parse ["-0", "-x", "123456789012345."] = .ok ⟨0, "123456789012345."⟩
#guard parse ["--signal", "0", "--exact", "--", "--app"] = .ok ⟨0, "--app"⟩
#guard parse ["--signal=sigint", "-x", "-"] = .ok ⟨2, "-"⟩
#guard parse ["--signal=65", "-x"] = .error "unknown signal"
#guard parse ["-x", "--"] = .error "missing name"
#guard parse ["-x", "--", "app", "extra"] = .error "expected a single name"
#guard parse ["-x", "--app"] = .error "use -- before an option-like name"
#guard parse [""] = .error "empty name"
#guard parse ["app"] = .error "expected an optional signal followed by -x or --exact and a name"

end Pkill

/-- Require an explicit, literal match of the Linux comm name.
Use `--` before an option-like name so a stray flag cannot select a process. -/
def runPkill : Applet := command
    "pkill [-SIGNAL | --signal SIGNAL | --signal=SIGNAL] (-x | --exact) [--] NAME" fun args => do
  let plan ← IO.ofExcept (Pkill.parse args)
  let count ← signalByName plan.name plan.signal
  if count == 0 then invalid "no matching processes"

/-- Standalone entry point for `pkill`. -/
abbrev PkillApplet := AppletTag "pkill" runPkill

end Lutils
