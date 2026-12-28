-- SPDX-License-Identifier: Apache-2.0
namespace Lutils.PosixRegex

/-- Both matchers support one-digit backreferences from `\1` through `\9`. -/
def captureLimit : Nat := 9

/-- Patterns and capture offsets use bytes in the C locale. -/
def fold (insensitive : Bool) (b : UInt8) : UInt8 :=
  if insensitive && 65 ≤ b && b ≤ 90 then b + 32 else b

def word (b : UInt8) : Bool :=
  (48 ≤ b && b ≤ 57) || (97 ≤ fold true b && fold true b ≤ 122) || b == 95

inductive Anchor where
  | beginLine | endLine | boundary | nonBoundary | beginWord | endWord
  deriving Inhabited

/-- Captures are numbered from one. An absent upper bound permits any
number of repetitions above the lower bound. -/
inductive Expr where
  | empty
  | byte (test : UInt8 → Bool)
  | anchor (kind : Anchor)
  | reference (index : Nat)
  | capture (index : Nat) (body : Expr)
  | concat (left right : Expr)
  | choice (left right : Expr)
  | times (body : Expr) (lower : Nat) (upper : Option Nat)
  deriving Inhabited

end Lutils.PosixRegex
