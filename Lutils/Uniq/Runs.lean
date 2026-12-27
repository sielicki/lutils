-- SPDX-License-Identifier: Apache-2.0

namespace Lutils.Uniq

variable {α β : Type}

-- Each key is computed once. The current run and completed runs are accumulated
-- backwards so that all steps, including long runs of duplicates, use cons.
@[specialize] private def collect [BEq β] (key : α → β) (previous : β)
    (current : List α) (done : List (List α)) : List α → List (List α)
  | [] => (current.reverse :: done).reverse
  | x :: xs =>
    let next := key x
    if previous == next then collect key next (x :: current) done xs
    else collect key next [x] (current.reverse :: done) xs

def runs [BEq β] (key : α → β) : List α → List (List α)
  | [] => []
  | x :: xs => collect key (key x) [x] [] xs

private theorem collect_flatten [BEq β] (key : α → β) (previous : β)
    (current : List α) (done : List (List α)) (xs : List α) :
    (collect key previous current done xs).flatten =
      done.reverse.flatten ++ current.reverse ++ xs := by
  induction xs generalizing previous current done with
  | nil => simp [collect]
  | cons x xs ih =>
    cases h : (previous == key x) <;> simp [collect, h, ih]

/-- Grouping preserves each record, including records equal only under the selected key. -/
theorem runs_flatten [BEq β] (key : α → β) (xs : List α) :
    (runs key xs).flatten = xs := by
  cases xs <;> simp [runs, collect_flatten]

def IsRun (key : α → β) (group : List α) : Prop :=
  group ≠ [] ∧ ∃ k, ∀ x ∈ group, key x = k

private theorem close_run (key : α → β) (previous : β) (current : List α)
    (done : List (List α)) (hne : current ≠ []) (same : ∀ x ∈ current, key x = previous)
    (valid : ∀ g ∈ done, IsRun key g) : ∀ g ∈ current.reverse :: done, IsRun key g := by
  intro g hg
  rcases List.mem_cons.mp hg with rfl | hg
  · exact ⟨by simpa using hne, previous, by simpa using same⟩
  · exact valid g hg

private theorem collect_valid [BEq β] [LawfulBEq β] (key : α → β) (previous : β)
    (current : List α) (done : List (List α)) (xs : List α)
    (hne : current ≠ []) (same : ∀ x ∈ current, key x = previous)
    (valid : ∀ g ∈ done, IsRun key g) : ∀ g ∈ collect key previous current done xs, IsRun key g := by
  induction xs generalizing previous current done with
  | nil =>
    simpa only [collect, List.mem_reverse] using close_run key previous current done hne same valid
  | cons x xs ih =>
    simp only [collect]
    split
    next equal =>
      apply ih
      · simp
      · intro y hy
        rcases List.mem_cons.mp hy with rfl | hy
        · rfl
        · exact (same y hy).trans (eq_of_beq equal)
      · exact valid
    next =>
      apply ih
      · simp
      · simp
      · exact close_run key previous current done hne same valid

/-- Every emitted group is nonempty and all its records have the same key. -/
theorem mem_runs [BEq β] [LawfulBEq β] (key : α → β) (xs : List α) :
    ∀ g ∈ runs key xs, IsRun key g := by
  cases xs with
  | nil => simp [runs]
  | cons x xs =>
    exact collect_valid key (key x) [x] [] xs (by simp) (by simp) (by simp)

private theorem collect_length [BEq β] (key : α → β) (prev : α)
    (current : List α) (done : List (List α)) (xs : List α) :
    (collect key (key prev) current done xs).length = done.length + 1 +
      ((prev :: xs).zip xs).countP (fun p => !(key p.1 == key p.2)) := by
  induction xs generalizing prev current done with
  | nil => simp [collect]
  | cons x xs ih =>
    cases eq : (key prev == key x) <;>
      simp [collect, ih, eq] <;> omega

/-- Exactly one group for the first record and one for each subsequent change of key. -/
theorem runs_length [BEq β] (key : α → β) (x : α) (xs : List α) :
    (runs key (x :: xs)).length = 1 +
      ((x :: xs).zip xs).countP (fun p => !(key p.1 == key p.2)) := by
  exact collect_length key x [x] [] xs

end Lutils.Uniq
