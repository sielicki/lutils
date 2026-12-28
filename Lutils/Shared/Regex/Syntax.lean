-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ascii

namespace Lutils.PosixRegex

/-- Both matchers support one-digit backreferences from `\1` through `\9`. -/
def captureLimit : Nat := 9

/-- Patterns and capture offsets use bytes in the C locale. -/
abbrev fold := Ascii.foldCase
abbrev word := Ascii.isWord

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
