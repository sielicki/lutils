-- SPDX-License-Identifier: Apache-2.0
-- Adapted from Anneal's scalar starter, copyright 2026 The Fuchsia Authors.
module
prelude
public import Expected
import Anneal.MirWp

namespace Proof
open Trusted.MirAst Trusted.MirSemantics Anneal.MirWp

set_option maxRecDepth 4096 in
theorem extraction : Spec.extracted Captured.program := by
  let entry := entryProgForBody Captured.program 0
  let query : Query := { args := [] }
  have run : execProg entry 32 query (· = Spec.permissions) := by rfl
  obtain ⟨safe, terminates, outcome, behavior, eq⟩ :=
    wellFormed_and_spec_of_wp entry query 32 (· = Spec.permissions) (wpProg_of_execProg run)
  exact ⟨safe, terminates, eq ▸ behavior⟩

public theorem verify : Expected.claim := by
  refine ⟨rfl, rfl, rfl, rfl, rfl, rfl, ?_, extraction⟩
  intro id body found
  cases id with
  | succ n => cases found
  | zero =>
    have eq : Captured.program.bodies[0] = body := Option.some.inj found
    subst body
    refine ⟨found, rfl, ?_⟩
    intro args valid _
    cases args with
    | nil => exact extraction.1.1
    | cons _ _ => cases valid

end Proof
