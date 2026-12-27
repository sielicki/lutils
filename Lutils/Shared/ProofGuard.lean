-- SPDX-License-Identifier: Apache-2.0
module
public meta import Lean.Elab.Command
public meta import Lean.Util.CollectAxioms

public meta section

namespace Lutils
open Lean Elab Command

/-- Match the standard assumptions in the repository's verification report. -/
private def extraAxioms (names : Array Name) : Array Name :=
  names.filter fun name => ![``propext, ``Classical.choice, ``Quot.sound].contains name

#guard extraAxioms #[``propext, `unexpected, ``Classical.choice, ``Quot.sound] == #[`unexpected]

/-- Check the transitive dependencies of each proof at its declaration site.
This catches changes to helper lemmas as well as changes to the proof itself. -/
scoped elab "#guard_proofs " ids:ident,+ : command => do
  for id in ids.getElems do
    let [name] ← liftCoreM (realizeGlobalConstWithInfos id)
      | throwErrorAt id "expected an unambiguous theorem name"
    let .thmInfo _ ← getConstInfo name
      | throwErrorAt id "expected a theorem"
    let extra := extraAxioms (← collectAxioms name)
    unless extra.isEmpty do
      throwErrorAt id "proof of {name} depends on additional axioms {extra.toList}"

/-- error: expected a theorem -/
#guard_msgs in
#guard_proofs Nat.add

end Lutils
