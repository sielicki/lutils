-- SPDX-License-Identifier: Apache-2.0
namespace Lutils.Diff

/-- Count matching lines from either end, stopping at the first mismatch. -/
@[specialize] private def scan (same : Nat → Bool) (i : Nat) : Nat → Nat
  | 0 => i
  | n + 1 => if same i then scan same (i + 1) n else i

private theorem scan_spec (same : Nat → Bool) (i remaining : Nat) :
    let stop := scan same i remaining
    stop ≤ i + remaining ∧ ∀ j, i ≤ j → j < stop → same j = true := by
  induction remaining generalizing i with
  | zero => exact ⟨Nat.le_refl i, fun _ lo hi => (Nat.not_lt_of_ge lo hi).elim⟩
  | succ n ih =>
    simp only [scan]
    split
    next ok =>
      obtain ⟨bound, agree⟩ := ih (i + 1)
      refine ⟨by omega, ?_⟩
      intro j lo hi
      by_cases eq : i = j
      · exact eq ▸ ok
      exact agree j (by omega) hi
    next => exact ⟨by omega, fun _ lo hi => (Nat.not_lt_of_ge lo hi).elim⟩

def bounds (left right : Array String) : Nat × Nat :=
  let limit := min left.size right.size
  let beginAt := scan (fun i => left[i]? == right[i]?) 0 limit
  let shared := scan (fun i => left[left.size - 1 - i]? == right[right.size - 1 - i]?)
    0 (limit - beginAt)
  (beginAt, shared)

/-- The skipped prefix and suffix never overlap and all skipped keys agree. -/
theorem bounds_spec (left right : Array String) :
    let (beginAt, shared) := bounds left right
    beginAt + shared ≤ min left.size right.size ∧
    (∀ i, i < beginAt → left[i]? = right[i]?) ∧
    ∀ i, i < shared → left[left.size - 1 - i]? = right[right.size - 1 - i]? := by
  let limit := min left.size right.size
  obtain ⟨front, before⟩ := scan_spec (fun i => left[i]? == right[i]?) 0 limit
  obtain ⟨back, after⟩ := scan_spec (fun i => left[left.size - 1 - i]? == right[right.size - 1 - i]?)
    0 (limit - (bounds left right).1)
  dsimp [bounds, limit] at front back ⊢
  exact ⟨by omega, fun i hi => eq_of_beq (before i (Nat.zero_le i) hi),
    fun i hi => eq_of_beq (after i (Nat.zero_le i) hi)⟩

end Lutils.Diff
