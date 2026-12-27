-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextArgs

namespace Lutils.Rfkill

inductive Selection where
  | all
  | byIndex (index : Nat)
  | byType (kind : String)
  deriving BEq

structure Query where
  base : System.FilePath
  selection : Selection

private def parseSelection : List String → Except String Selection
  | ["list"] | ["list", "all"] => .ok .all
  | ["list", "wifi"] => .ok (.byType "wlan")
  | ["list", "ultrawideband"] => .ok (.byType "uwb")
  | ["list", value] => do
    if let some index := value.toNat? then return .byIndex index
    if ["wlan", "bluetooth", "uwb", "wimax", "wwan", "gps", "fm", "nfc"].contains value then
      return .byType value
    throw "invalid arguments (see --help)"
  | _ => .error "invalid arguments (see --help)"

def parseQuery (args : List String) : Except String Query := do
  let opts ← TextApplet.parseArgs args [] ["--sysroot"]
  let root := System.FilePath.mk (opts.get "--sysroot" "/")
  let selection ← parseSelection opts.operands
  return ⟨root / "sys/class/rfkill", selection⟩

def radioIndex? (name : String) : Option Nat :=
  match (name.drop 6).copy.toNat? with
  | some i => if name = s!"rfkill{i}" then some i else none
  | none => none

/-- Reconstructing a sysfs path cannot reinterpret a noncanonical entry. -/
theorem radioIndex_canonical (name : String) (i : Nat) (h : radioIndex? name = some i) :
    name = s!"rfkill{i}" := by
  unfold radioIndex? at h
  split at h
  · split at h
    · cases h
      assumption
    · contradiction
  · contradiction

/-- Select by index before opening even the type file. -/
def Selection.indices (s : Selection) (names : List String) : List Nat :=
  let ids := names.filterMap radioIndex?
  match s with
  | .byIndex requested => ids.filter (· == requested)
  | _ => ids.mergeSort

theorem Selection.byIndex_iff (names : List String) (requested i : Nat) :
    i ∈ (Selection.byIndex requested).indices names ↔
      (∃ name ∈ names, radioIndex? name = some i) ∧ i = requested := by
  simp [Selection.indices, List.mem_filterMap]

def Selection.accepts (s : Selection) (kind : String) : Bool :=
  match s with
  | .byType selected => selected == kind
  | _ => true

def parseBlocked (path : System.FilePath) : String → Except String Bool
  | "0" => .ok false
  | "1" => .ok true
  | _ => .error s!"invalid block state in {path}"

def report (i : Nat) (name kind : String) (soft hard : Bool) : String :=
  let label := fun b : Bool => if b then "yes" else "no"
  s!"{i}: {name}: {kind}\n\tSoft blocked: {label soft}\n\tHard blocked: {label hard}"

#guard (parseSelection ["list", "wifi"]).toOption == some (.byType "wlan")
#guard (parseSelection ["list", "0"]).toOption == some (.byIndex 0)
#guard (parseQuery ["block", "0"]).toOption.isNone
#guard Selection.all.indices ["rfkill10", "rfkill2", "rfkill01", "foobar4"] == [2, 10]
#guard (Selection.byIndex 2).indices ["rfkill0", "rfkill2"] == [2]
#guard !(Selection.byType "wlan").accepts "fm"
#guard (parseBlocked "/radio/soft" "1").toOption == some true
#guard (parseBlocked "/radio/hard" "0").toOption == some false
#guard (parseBlocked "/radio/soft" "2").toOption.isNone
#guard report 0 "phy0" "wlan" true false ==
  "0: phy0: wlan\n\tSoft blocked: yes\n\tHard blocked: no"

end Lutils.Rfkill
