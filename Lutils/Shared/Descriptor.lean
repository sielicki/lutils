-- SPDX-License-Identifier: Apache-2.0
namespace Lutils.Descriptor

@[extern "lu_close"] private opaque close (fd : UInt32) : IO Unit

/-- Preserve the original error. A delayed write error matters even when
all earlier writes completed successfully. -/
def finish {ε α : Type} (result : Except ε α) (closed : Except ε Unit) : Except ε α :=
  match result, closed with
  | .error e, _ | .ok _, .error e => .error e
  | .ok value, .ok _ => .ok value

theorem finish_ok_iff {ε α : Type} (result : Except ε α) (closed : Except ε Unit) (value : α) :
    finish result closed = .ok value ↔ result = .ok value ∧ closed = .ok () := by
  cases result <;> cases closed <;> simp [finish]

theorem finish_error {ε α : Type} (error : ε) (closed : Except ε Unit) :
    finish (α := α) (.error error) closed = .error error := rfl

/-- Consume an owned descriptor exactly once. Never retry a failed close,
since the OS may have reused the descriptor number. -/
def withFd {α : Type} (fd : UInt32) (body : UInt32 → IO α) (checkClose : Bool := false) : IO α := do
  let result ← (body fd).toBaseIO
  let closed ← (close fd).toBaseIO
  match if checkClose then finish result closed else result with
  | .error e => throw e
  | .ok value => return value

end Lutils.Descriptor
