-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
import Lutils.Shared.Cli
import Lutils.Shared.ProofGuard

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

/-- Prefer the current selinuxfs mount to the legacy mount under the same root. -/
def Query.directories (query : Query) : List System.FilePath :=
  [query.root / "sys/fs/selinux/booleans", query.root / "selinux/booleans"]

open scoped TextApplet in
def parseQuery (args : List String) : Except String Query := do
  let opts ← cli% args ["-a", "--sysroot" : required]
  let root := System.FilePath.mk (opts.get "--sysroot" "/")
  if opts.has "-a" then
    if opts.operands.isEmpty then return ⟨root, .all⟩
  else if h : validNames opts.operands then
    return ⟨root, .named opts.operands h⟩
  throw "invalid arguments (see --help)"

/-- After the terminator every operand is a literal name, even "-a" or
"--sysroot=...". No suffix can switch to enumeration or redirect the root.
The same path checks still apply to every element. -/
theorem parseQuery_after_terminator (names : List String) :
    parseQuery ("--" :: names) =
      if valid : validNames names then
        .ok ⟨System.FilePath.mk "/", .named names valid⟩
      else .error "invalid arguments (see --help)" := by
  unfold parseQuery
  rw [TextApplet.parseArgs_after_terminator]
  rfl

#guard (parseQuery ["--", ".."]).toOption.isNone
#guard match parseQuery ["--", "--sysroot=tree", "-a"] with
  | .ok ⟨root, .named names _⟩ => root.toString == "/" && names == ["--sysroot=tree", "-a"]
  | _ => false

#guard match parseQuery ["--sysroot=root", "-a"] with
  | .ok q@{ selection := .all, .. } =>
    q.directories.map (·.toString) == ["root/sys/fs/selinux/booleans", "root/selinux/booleans"]
  | _ => false
#guard (parseQuery ["--sysroot"]).toOption.isNone
#guard (parseQuery ["ok", "../other"]).toOption.isNone
#guard (parseQuery ["-a", "ok"]).toOption.isNone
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
def renderBits (name : String) (active next : Bool) : String :=
  let extra := if active == next then "" else s!" pending: {label next}"
  s!"{name} --> {label active}{extra}"

def renderState (name raw : String) : Except String String :=
  match raw.trimAscii.copy.splitOn " " with
  | [current, pending] => do
    let active ← parseBit current
    renderBits name active <$> parseBit pending
  | _ => .error s!"invalid boolean state for {name}"

/-- Only two exact bits produce a line, in current-then-pending order. -/
theorem renderState_iff (name raw line : String) :
    renderState name raw = .ok line ↔ ∃ active next : Bool,
      raw.trimAscii.copy.splitOn " " = [if active then "1" else "0", if next then "1" else "0"] ∧
      line = renderBits name active next := by
  unfold renderState
  generalize raw.trimAscii.copy.splitOn " " = fields
  match fields with
  | [] | [_] | _ :: _ :: _ :: _ => simp
  | [current, pending] =>
    simp only [List.cons.injEq, ← parseBit_iff]
    cases parseBit current <;> simp [Bind.bind, Except.bind, and_assoc]

#guard renderState "a" "1 0\n" = .ok "a --> on pending: off"
#guard renderState "a" "0 1" = .ok "a --> off pending: on"
#guard renderState "a" "1 1" = .ok "a --> on"
#guard renderState "a" "0 0" = .ok "a --> off"
#guard renderState "a" "1 01" = .error "invalid SELinux boolean value"
#guard renderState "a" "2 0" = .error "invalid SELinux boolean value"
#guard renderState "a" "1  0" = .error "invalid boolean state for a"

#guard_proofs validNames_iff, parseQuery_after_terminator, parseBit_iff, renderState_iff

end Lutils.Getsebool
