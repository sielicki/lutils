-- SPDX-License-Identifier: Apache-2.0
/- Numeric and symbolic file permissions shared by chmod and install. -/

namespace Lutils.Mode

/-- All permission and special bits, excluding the file type. -/
def permissionMask : Nat := 0o7777

private def setIdMask : Nat := 0o6000
private def stickyBit : Nat := 0o1000
private def readMask : Nat := 0o444
private def writeMask : Nat := 0o222
private def executeMask : Nat := 0o111

-- Each symbolic class also controls its corresponding special bit.
private def userScope : Nat := 0o4700
private def groupScope : Nat := 0o2070
private def otherScope : Nat := 0o1007

private def bitsPerClass : Nat := 3
private def classMask : Nat := 0o7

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
  | ['u'] => return .copy (2 * bitsPerClass)
  | ['g'] => return .copy bitsPerClass
  | ['o'] => return .copy 0
  | _ =>
    let mut bits := 0
    let mut conditional := false
    for c in chars do
      match c with
      | 'r' => bits := bits ||| readMask
      | 'w' => bits := bits ||| writeMask
      | 'x' => bits := bits ||| executeMask
      | 'X' => conditional := true
      | 't' => bits := bits ||| stickyBit
      | 's' => bits := bits ||| setIdMask
      | 'u' | 'g' | 'o' => throw "invalid permission copy"
      | _ => throw "invalid symbolic mode"
    return .literal bits conditional

private def Permissions.bits (mode : Nat) (dir : Bool) : Permissions → Nat
  -- The execute mask has a 1 in each class, so multiplication repeats the rwx triplet.
  | .copy shift => ((mode >>> shift) &&& classMask) * executeMask
  | .literal bits conditional =>
    if conditional && (dir || mode &&& executeMask != 0) then bits ||| executeMask else bits

structure Action where
  op : Op
  scope : Nat
  useMask : Bool
  perms : Permissions

def Action.apply (a : Action) (mode mask : Nat) (dir : Bool) : Nat :=
  let requested := a.perms.bits mode dir
  let scope := if a.useMask then a.scope &&& (permissionMask ^^^ mask) else a.scope
  let bits := requested &&& scope
  match a.op with
  | .add => mode ||| bits
  | .remove => mode &&& (permissionMask ^^^ bits)
  | .assign =>
    let keep := if dir && requested &&& setIdMask == 0 then setIdMask else 0
    (mode &&& ((permissionMask ^^^ a.scope) ||| keep)) ||| bits

/-- A symbolic action cannot change a permission bit outside its class. -/
theorem Action.outside_scope (a : Action) (mode mask : Nat) (dir : Bool) (i : Nat)
    (valid : permissionMask.testBit i = true) (outside : a.scope.testBit i = false) :
    (a.apply mode mask dir).testBit i = mode.testBit i := by
  unfold Action.apply
  cases a.op <;> cases a.useMask <;> simp [valid, outside]

/-- Omitted classes respect the umask when adding permissions. -/
theorem Action.masked_add (a : Action) (mode mask : Nat) (dir : Bool) (i : Nat)
    (add : a.op = .add) (omitted : a.useMask = true)
    (valid : permissionMask.testBit i = true) (blocked : mask.testBit i = true) :
    (a.apply mode mask dir).testBit i = mode.testBit i := by
  simp [Action.apply, add, omitted, valid, blocked]

private def parseClause (acc : Array Action) (clause : String) : Except String (Array Action) := do
  let (who, rest) := clause.toList.span (fun c => "ugoa".contains c)
  let mut scope := if who.isEmpty || who.contains 'a' then permissionMask else 0
  if who.contains 'u' then scope := scope ||| userScope
  if who.contains 'g' then scope := scope ||| groupScope
  if who.contains 'o' then scope := scope ||| otherScope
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

-- A fifth octal digit lets a numeric mode clear a directory's set-ID bits.
private def maxDigitsPreservingIds : Nat := 4

def parse (raw : String) : Except String Spec := do
  if raw.isEmpty then throw "empty mode"
  if raw.toList.all Char.isDigit then
    let mut bits := 0
    for digit in raw.toList do
      if digit > '7' then throw "invalid octal mode"
      bits := bits * 8 + (digit.toNat - '0'.toNat)
      if bits > permissionMask then throw "mode out of range"
    return .numeric bits (raw.length <= maxDigitsPreservingIds)
  return .symbolic (← (raw.splitOn ",").foldlM parseClause #[])

def Spec.apply (spec : Spec) (old mask : Nat) (dir : Bool) : Nat :=
  match spec with
  | .numeric bits preserveIds => if dir && preserveIds then bits ||| (old &&& setIdMask) else bits
  | .symbolic actions => actions.foldl (fun mode a => a.apply mode mask dir) old

/-- A sequence of symbolic actions preserves every bit outside all its scopes. -/
theorem Spec.outside_scope (actions : Array Action) (old mask : Nat) (dir : Bool) (i : Nat)
    (valid : permissionMask.testBit i = true) (outside : ∀ a ∈ actions, a.scope.testBit i = false) :
    ((Spec.symbolic actions).apply old mask dir).testBit i = old.testBit i := by
  rw [Spec.apply, ← Array.foldl_toList]
  have h : ∀ a ∈ actions.toList, a.scope.testBit i = false := by simpa using outside
  revert h
  induction actions.toList generalizing old with
  | nil => exact fun _ => rfl
  | cons a rest ih =>
    intro h
    simp only [List.forall_mem_cons] at h
    exact (ih (a.apply old mask dir) h.2).trans (a.outside_scope old mask dir i valid h.1)

/-- Parse a constant mode once at elaboration. Copies and conditional execute
remain actions, so they still use each file's permissions at application time. -/
scoped macro "mode% " raw:str : term => do
  match parse raw.getString with
  | .error msg => Lean.Macro.throwErrorAt raw msg
  | .ok (.numeric bits preserve) => `(Spec.numeric $(Lean.quote bits) $(Lean.quote preserve))
  | .ok (.symbolic actions) =>
    let terms ← actions.mapM fun a => do
      let op ← match a.op with
        | .add => `(Op.add)
        | .remove => `(Op.remove)
        | .assign => `(Op.assign)
      let perms ← match a.perms with
        | .copy shift => `(Permissions.copy $(Lean.quote shift))
        | .literal bits cond => `(Permissions.literal $(Lean.quote bits) $(Lean.quote cond))
      `(Action.mk $op $(Lean.quote a.scope) $(Lean.quote a.useMask) $perms)
    `(Spec.symbolic #[$terms,*])

#guard (mode% "u+x,g=u,o-rwx").apply 0o644 0 false == 0o770
#guard (mode% "u+w,u-s,g-s").apply 0o6555 0 false == 0o755
#guard (mode% "u=rw+x-w").apply 0 0 false == 0o500
#guard (mode% "+w").apply 0o444 0o022 false == 0o644
#guard [false, true].map ((mode% "a+X").apply 0o644 0) == [0o644, 0o755]
#guard (mode% "g+X").apply 0o601 0 false == 0o611
#guard [mode% "755", mode% "0755", mode% "00755"].map (·.apply 0o2700 0 true) ==
  [0o2755, 0o2755, 0o755]

/-- error: invalid permission copy -/
#guard_msgs in
example := mode% "u=rg"

#guard (parse "888").toOption.isNone
#guard (parse "10000").toOption.isNone

end Lutils.Mode
