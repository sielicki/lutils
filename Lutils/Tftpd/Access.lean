-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Tftp.Wire

namespace Lutils.Tftp

/-- Every openat call receives a single visible name. Backslashes are
excluded as well so the path policy is independent of the host platform. -/
def allowedName (part : String) : Bool :=
  validField part && !part.startsWith "." && !part.contains '/' && !part.contains '\\'

def pathComponents (path : String) : Option (List String) :=
  let parts := path.splitOn "/"
  if parts.all allowedName then some parts else none

theorem path_components_safe (path : String) (parts : List String)
    (h : pathComponents path = some parts) :
    ∀ p ∈ parts, validField p = true ∧ p.startsWith "." = false ∧
      p.contains '/' = false ∧ p.contains '\\' = false := by
  dsimp only [pathComponents] at h
  split at h
  next all =>
    cases h
    rw [List.all_eq_true] at all
    intro p hp
    simpa [allowedName, and_assoc] using all p hp
  next => contradiction

theorem no_parent_reference (path : String) (parts : List String)
    (h : pathComponents path = some parts) : ".." ∉ parts := by
  intro bad
  have hidden := (path_components_safe path parts h ".." bad).2.1
  rw [String.startsWith_string_eq_false_iff] at hidden
  exact hidden ⟨['.'], rfl⟩

inductive Access where
  | readOnly
  | create
  deriving DecidableEq, BEq

def authorize (access : Access) (r : Request) : Except Fault (List String) := do
  if r.direction == .write && access == .readOnly then throw .access
  let some parts := pathComponents r.filename | throw .access
  return parts

theorem read_only (name : String) (mode : Mode) (opts : Fields) :
    authorize .readOnly ⟨.write, name, mode, opts⟩ = .error .access := rfl

#guard pathComponents "boot/linux" == some ["boot", "linux"]
#guard ["", "/", "/file", "x/", "ok//file", "./x", "a/../b", "a/.hidden", "a\\b",
    "x\x00y", "x\ny"].all fun s => (pathComponents s).isNone

end Lutils.Tftp
