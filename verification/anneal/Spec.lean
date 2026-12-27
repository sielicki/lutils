-- SPDX-License-Identifier: Apache-2.0
-- Adapted from Anneal's scalar starter, copyright 2026 The Fuchsia Authors.
module
prelude
public import Trusted.MirSemantics

@[expose] public section
namespace Spec
open Trusted.MirAst Trusted.MirSemantics

-- Expected octal 0750, specified independently of Rust's bitwise operations.
def permissions : TerminalOut :=
  .returned ⟨.scalar ⟨.i64, false, BitVec.ofNat 128 488⟩, ⟨[]⟩⟩

noncomputable def extracted (p : Program) : Prop :=
  let entry := entryProgForBody p 0
  let query : Query := { args := [] }
  SatisfiesPost entry query (· = permissions) ∧
    (¬ Diverges entry query) ∧ Behavior entry query permissions

noncomputable def specs : Specs := ⟨fun _ _ => True, extracted⟩

end Spec
end
