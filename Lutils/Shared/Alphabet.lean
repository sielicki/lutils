-- SPDX-License-Identifier: Apache-2.0
module
public meta import Lean.Elab.Term

public meta section

namespace Lutils.BaseEncoding
open Lean Elab Term

/-- An encoding alphabet is a sequence of distinct printable ASCII digits.
The expected vector length comes from the codec, so changing its width or
losing a digit is a compile-time error at the literal. -/
scoped elab "alphabet% " digits:str : term <= expected => do
  let text := digits.getString
  let mut seen : Array Char := #[]
  for c in text.toList do
    unless 33 ≤ c.toNat && c.toNat ≤ 126 do
      throwErrorAt digits "expected visible ASCII digits in encoding alphabet"
    if seen.contains c then
      throwErrorAt digits "duplicate encoding digit '{c}'"
    seen := seen.push c
  let size := mkNatLit seen.size
  let type ← Meta.mkAppM ``Vector #[mkConst ``UInt8, size]
  unless ← Meta.isDefEq type expected do
    throwErrorAt digits "alphabet has {seen.size} digits, expected {expected}"
  elabTermEnsuringType (← `(Vector.mk ($digits:str).toUTF8.data (by decide))) type

end Lutils.BaseEncoding
