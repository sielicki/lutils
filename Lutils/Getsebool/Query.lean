-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextArgs

namespace Lutils.Getsebool

inductive Selection where
  | all
  | named (first : String) (rest : List String)

structure Query where
  root : System.FilePath
  selection : Selection

def parseQuery (args : List String) : Except String Query := do
  let opts ← TextApplet.parseArgs args ["-a"] ["--sysroot"]
  let root := System.FilePath.mk (opts.get "--sysroot" "/")
  let invalid := "invalid arguments (see --help)"
  match opts.has "-a", opts.operands with
  | true, [] => return ⟨root, .all⟩
  | false, first :: rest =>
    for name in opts.operands do
      if name.isEmpty || name == "." || name == ".." || name.contains '/' then throw invalid
    return ⟨root, .named first rest⟩
  | _, _ => throw invalid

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
