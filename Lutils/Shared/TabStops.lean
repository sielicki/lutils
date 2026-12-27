-- SPDX-License-Identifier: Apache-2.0
/- Shared tab-stop types and parsing for expand and unexpand. -/
namespace Lutils

/-- A tab period cannot be zero. -/
structure TabWidth where
  value : Nat
  positive : 0 < value

def TabWidth.eight : TabWidth := ⟨8, by decide⟩

/-- The next multiple of a positive period is strictly after the column. -/
def TabWidth.next (width : TabWidth) (column : Nat) : Nat :=
  column + (width.value - column % width.value)

theorem TabWidth.next_gt (width : TabWidth) (column : Nat) :
    column < width.next column := by
  unfold TabWidth.next
  have h := Nat.mod_lt column width.positive
  omega

/-- Even at a stop, the next tab advances to the following multiple. -/
theorem TabWidth.next_eq_mul (width : TabWidth) (column : Nat) :
    width.next column = width.value * (column / width.value + 1) := by
  rw [TabWidth.next, Nat.mul_add, Nat.mul_one]
  have division := Nat.mod_add_div column width.value
  have bound := Nat.mod_lt column width.positive
  omega

/-- The next tab never skips a later multiple of the width. -/
theorem TabWidth.next_le_iff (width : TabWidth) {column stop : Nat}
    (h : width.value ∣ stop) : width.next column ≤ stop ↔ column < stop := by
  refine ⟨Nat.lt_of_lt_of_le (width.next_gt column), fun lt => ?_⟩
  obtain ⟨n, rfl⟩ := h
  rw [TabWidth.next_eq_mul]
  rw [Nat.mul_comm width.value n] at lt
  exact Nat.mul_le_mul_left _ ((Nat.div_lt_iff_lt_mul width.positive).mpr lt)

/-- Explicit stops may end, or continue at an absolute or relative period. -/
inductive TabRepeat where
  | absolute (width : TabWidth)
  | relative (width : TabWidth)

inductive ExpandStops where
  | periodic (width : TabWidth)
  | listed (stops : Array TabWidth) (continuation : Option TabRepeat)

/-- No stop remains once a finite list is exhausted. A relative period
continues from the last listed stop, an absolute one from column zero. -/
def ExpandStops.next? (stops : ExpandStops) (column : Nat) : Option Nat :=
  match stops with
  | .periodic width => some (width.next column)
  | .listed values continuation =>
      match values.find? (fun w => w.value > column) with
      | some stop => some stop.value
      | none =>
          match continuation with
          | none => none
          | some (.absolute width) => some (width.next column)
          | some (.relative width) =>
              let origin := (values.back?.map TabWidth.value).getD 0
              some (origin + width.next (column - origin))

def ExpandStops.hasNext (stops : ExpandStops) (column : Nat) : Bool :=
  (stops.next? column).isSome

/-- Beyond the last explicit stop, a tab advances by a single column. -/
def ExpandStops.next (stops : ExpandStops) (column : Nat) : Nat :=
  (stops.next? column).getD (column + 1)

theorem ExpandStops.next_gt (stops : ExpandStops) (column : Nat) :
    column < stops.next column := by
  cases stops with
  | periodic width => exact width.next_gt column
  | listed values continuation =>
    simp only [ExpandStops.next, ExpandStops.next?]
    cases h : values.find? (fun w => w.value > column) with
    | some stop =>
      have found := Array.find?_some h
      exact of_decide_eq_true found
    | none =>
      cases continuation with
      | none => exact Nat.lt_succ_self column
      | some period =>
        cases period with
        | absolute width => exact width.next_gt column
        | relative width =>
          let origin := (values.back?.map TabWidth.value).getD 0
          change column < origin + width.next (column - origin)
          have step := width.next_gt (column - origin)
          omega

theorem ExpandStops.exhausted (stops : ExpandStops) (column : Nat)
    (h : stops.hasNext column = false) : stops.next column = column + 1 := by
  unfold ExpandStops.hasNext at h
  unfold ExpandStops.next
  cases hs : stops.next? column <;> simp_all

def parseTabWidth (value : String) : Except String TabWidth :=
  match value.toNat? with
  | some n => if h : 0 < n then .ok ⟨n, h⟩
              else .error "tab size cannot be 0"
  | none => .error s!"invalid tab size: '{value}'"

/-- A pure parser for positive, strictly increasing stop columns. -/
def parseExpandStops (value : String) : Except String ExpandStops := do
  let tokens := (value.splitToList fun c => c == ',' || c == ' ' || c == '\t').filter (!·.isEmpty)
  if tokens.isEmpty then return .periodic TabWidth.eight
  let mut fixed : Array TabWidth := #[]
  let mut continuation : Option TabRepeat := none
  for token in tokens do
    if continuation.isSome then throw s!"invalid tab stops: '{value}'"
    if token.startsWith "/" || token.startsWith "+" then
      let width ← parseTabWidth (String.ofList (token.toList.drop 1))
      continuation := some (if token.startsWith "/" then .absolute width else .relative width)
    else
      let width ← parseTabWidth token
      if let some previous := fixed.back? then
        if width.value ≤ previous.value then throw "tab sizes must be ascending"
      fixed := fixed.push width
  match fixed, continuation with
  | #[width], none => return .periodic width
  | _, _ => return .listed fixed continuation

#guard ((parseExpandStops "4").toOption.map (·.next 3)) == some 4
#guard ((parseExpandStops "4").toOption.map (·.next 4)) == some 8
#guard ((parseExpandStops "2,5").toOption.map (·.next 5)) == some 6
#guard ((parseExpandStops "2,5").toOption.map (·.hasNext 5)) == some false
#guard ((parseExpandStops "2,5,+4").toOption.map (·.next 5)) == some 9
#guard ((parseExpandStops "2,5,/4").toOption.map (·.next 5)) == some 8
#guard ((parseExpandStops "2,5,+4").toOption.map (·.next 8)) == some 9
#guard ((parseExpandStops "2,5,/4").toOption.map (·.next 8)) == some 12
#guard (parseExpandStops "2,2").toOption.isNone
#guard (parseExpandStops "2,+0").toOption.isNone
#guard (parseExpandStops "2,/4,8").toOption.isNone

end Lutils
