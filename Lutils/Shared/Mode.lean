-- SPDX-License-Identifier: Apache-2.0
/- Numeric and symbolic file permissions shared by chmod and install. -/
import Lutils.Shared.ProofGuard

namespace Lutils.Mode

inductive Op where
  | add | remove | assign

private def op? : Char → Option Op
  | '+' => some .add
  | '-' => some .remove
  | '=' => some .assign
  | _ => none

/-- A copy and conditional execute both depend on the file's mode at this
point in the sequence, so they must be resolved per file. -/
inductive Permissions where
  | copy (shift : Nat)
  | literal (bits : Nat) (conditionalExec : Bool)

private def permissions (chars : List Char) : Except String Permissions := do
  match chars with
  | ['u'] => return .copy 6
  | ['g'] => return .copy 3
  | ['o'] => return .copy 0
  | _ =>
    let mut bits := 0
    let mut conditional := false
    for c in chars do
      match c with
      | 'r' => bits := bits ||| 0o444
      | 'w' => bits := bits ||| 0o222
      | 'x' => bits := bits ||| 0o111
      | 'X' => conditional := true
      | 't' => bits := bits ||| 0o1000
      | 's' => bits := bits ||| 0o6000
      | 'u' | 'g' | 'o' => throw "invalid permission copy"
      | _ => throw "invalid symbolic mode"
    return .literal bits conditional

private def Permissions.bits (mode : Nat) (dir : Bool) : Permissions → Nat
  | .copy shift => ((mode >>> shift) &&& 7) * 0o111
  | .literal bits conditional =>
    if conditional && (dir || mode &&& 0o111 != 0) then bits ||| 0o111 else bits

structure Action where
  op : Op
  scope : Nat
  useMask : Bool
  perms : Permissions

def Action.apply (a : Action) (mode mask : Nat) (dir : Bool) : Nat :=
  let requested := a.perms.bits mode dir
  let scope := if a.useMask then a.scope &&& (0o7777 ^^^ mask) else a.scope
  let bits := requested &&& scope
  match a.op with
  | .add => mode ||| bits
  | .remove => mode &&& (0o7777 ^^^ bits)
  | .assign =>
    let keep := if dir && requested &&& 0o6000 == 0 then 0o6000 else 0
    (mode &&& ((0o7777 ^^^ a.scope) ||| keep)) ||| bits

/-- A symbolic action cannot change a permission bit outside its class. -/
theorem Action.outside_scope (a : Action) (mode mask : Nat) (dir : Bool) (i : Nat)
    (valid : (0o7777 : Nat).testBit i = true) (outside : a.scope.testBit i = false) :
    (a.apply mode mask dir).testBit i = mode.testBit i := by
  unfold Action.apply
  cases a.op <;> cases a.useMask <;> simp [valid, outside]

/-- Omitted classes respect the umask when adding permissions. -/
theorem Action.masked_add (a : Action) (mode mask : Nat) (dir : Bool) (i : Nat)
    (add : a.op = .add) (omitted : a.useMask = true)
    (valid : (0o7777 : Nat).testBit i = true) (blocked : mask.testBit i = true) :
    (a.apply mode mask dir).testBit i = mode.testBit i := by
  simp [Action.apply, add, omitted, valid, blocked]

#guard_proofs Action.outside_scope, Action.masked_add

private def parseClause (acc : Array Action) (clause : String) : Except String (Array Action) := do
  let (who, rest) := clause.toList.span (fun c => "ugoa".contains c)
  let mut scope := if who.isEmpty || who.contains 'a' then 0o7777 else 0
  if who.contains 'u' then scope := scope ||| 0o4700
  if who.contains 'g' then scope := scope ||| 0o2070
  if who.contains 'o' then scope := scope ||| 0o1007
  let first :: tail := rest | throw "expected mode action"
  let some op := op? first | throw "invalid mode action"
  let mut current := op
  let mut chars : List Char := []
  let mut actions := acc
  for c in tail do
    if let some nextOp := op? c then
      actions := actions.push ⟨current, scope, who.isEmpty, ← permissions chars.reverse⟩
      current := nextOp
      chars := []
    else chars := c :: chars
  return actions.push ⟨current, scope, who.isEmpty, ← permissions chars.reverse⟩

inductive Spec where
  | numeric (bits : Nat) (preserveIds : Bool)
  | symbolic (actions : Array Action)

def parse (raw : String) : Except String Spec := do
  if raw.isEmpty then throw "empty mode"
  if raw.toList.all Char.isDigit then
    let mut bits := 0
    for digit in raw.toList do
      if digit > '7' then throw "invalid octal mode"
      bits := bits * 8 + (digit.toNat - '0'.toNat)
      if bits > 0o7777 then throw "mode out of range"
    return .numeric bits (raw.length <= 4)
  return .symbolic (← (raw.splitOn ",").foldlM parseClause #[])

def Spec.apply (spec : Spec) (old mask : Nat) (dir : Bool) : Nat :=
  match spec with
  | .numeric bits preserveIds => if dir && preserveIds then bits ||| (old &&& 0o6000) else bits
  | .symbolic actions => actions.foldl (fun mode a => a.apply mode mask dir) old

#guard ((parse "u+x,g=u,o-rwx").toOption.map (·.apply 0o644 0 false)) == some 0o770
#guard ((parse "a+X").toOption.map (·.apply 0o644 0 false)) == some 0o644
#guard ((parse "a+X").toOption.map (·.apply 0o644 0 true)) == some 0o755
#guard ((parse "u=rw+x-w").toOption.map (·.apply 0 0 false)) == some 0o500
#guard ((parse "+w").toOption.map (·.apply 0o444 0o022 false)) == some 0o644
#guard ((parse "755").toOption.map (·.apply 0o2700 0 true)) == some 0o2755
#guard ((parse "00755").toOption.map (·.apply 0o2700 0 true)) == some 0o755
#guard (parse "u=rg").toOption.isNone
#guard (parse "888").toOption.isNone
#guard (parse "10000").toOption.isNone

end Lutils.Mode
