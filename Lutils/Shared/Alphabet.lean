-- SPDX-License-Identifier: Apache-2.0
module

public section

namespace Lutils.BaseEncoding

/-- An encoding alphabet is a sequence of distinct printable ASCII digits.
The expected vector length comes from the codec, so changing its width or
losing a digit is a compile-time error at the literal. -/
scoped macro "alphabet% " digits:str : term => do
  let text := digits.getString
  let mut seen : Array Char := #[]
  for c in text.toList do
    unless 33 ≤ c.toNat && c.toNat ≤ 126 do
      Lean.Macro.throwErrorAt digits "expected visible ASCII digits in encoding alphabet"
    if seen.contains c then
      Lean.Macro.throwErrorAt digits s!"duplicate encoding digit '{c}'"
    seen := seen.push c
  -- Make the inferred length part of the term's type. The expected type at
  -- the call site checks its width without importing Lean's elaborator.
  `((Vector.mk ($digits:str).toUTF8.data (by decide) : Vector UInt8 $(Lean.quote seen.size)))

end Lutils.BaseEncoding
