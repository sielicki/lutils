-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextArgs

namespace Lutils.Getsebool

/-- Explicit selections contain one or more single path components. -/
def validNames (names : List String) : Bool :=
  !names.isEmpty && names.all fun name =>
    name != "" && name != "." && name != ".." && !name.contains '/'

theorem validNames_iff (names : List String) :
    validNames names = true ↔ names ≠ [] ∧
      ∀ name ∈ names, name ≠ "" ∧ name ≠ "." ∧ name ≠ ".." ∧ name.contains '/' = false := by
  simp [validNames, and_assoc]

inductive Selection where
  | all
  | named (names : List String) (valid : validNames names)

structure Query where
  root : System.FilePath
  selection : Selection

def parseQuery (args : List String) : Except String Query := do
  let opts ← TextApplet.parseArgs args ["-a"] ["--sysroot"]
  let root := System.FilePath.mk (opts.get "--sysroot" "/")
  if opts.has "-a" then
    if opts.operands.isEmpty then return ⟨root, .all⟩
  else if h : validNames opts.operands then
    return ⟨root, .named opts.operands h⟩
  throw "invalid arguments (see --help)"

#guard match parseQuery ["--", "-a", ".hidden", "-a"] with
  | .ok { selection := .named names _, .. } => names == ["-a", ".hidden", "-a"]
  | _ => false
#guard !validNames []
#guard !validNames ["first", ""]
#guard !validNames ["."]
#guard !validNames ["first", "..", "last"]

def parseBit (s : String) : Except String Bool :=
  if s = "0" then .ok false
  else if s = "1" then .ok true
  else .error "invalid SELinux boolean value"

/-- Decoding is exact. No other spelling can silently enable or disable a flag. -/
theorem parseBit_iff (s : String) (b : Bool) :
    parseBit s = .ok b ↔ s = (if b then "1" else "0") := by
  unfold parseBit
  split
  · subst s
    cases b <;> simp +decide
  · split
    · subst s
      cases b <;> simp +decide
    · cases b <;> simp_all

private def label (bit : Bool) : String := if bit then "on" else "off"

/-- A pending change is visible exactly when the two selinuxfs bits differ. -/
def renderState (name raw : String) : Except String String := do
  let [current, pending] := raw.trimAscii.copy.splitOn " "
    | throw s!"invalid boolean state for {name}"
  let active ← parseBit current
  let next ← parseBit pending
  let extra := if active == next then "" else s!" pending: {label next}"
  return s!"{name} --> {label active}{extra}"

#guard (renderState "a" "1 0\n").toOption == some "a --> on pending: off"
#guard (renderState "a" "0 1").toOption == some "a --> off pending: on"
#guard (renderState "a" "1 1").toOption == some "a --> on"
#guard (renderState "a" "0 0").toOption == some "a --> off"
#guard (renderState "a" "1 01").toOption.isNone
#guard (parseQuery ["ok", "../other"]).toOption.isNone
#guard (parseQuery ["-a", "ok"]).toOption.isNone

end Lutils.Getsebool
