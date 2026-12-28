-- SPDX-License-Identifier: Apache-2.0
namespace Lutils.ProcessId

/-- Upper bound of the signed pid_t representation, independent of the
kernel's current PID allocation limit. Some operations also accept zero. -/
def maxValue : Nat := Int32.maxValue.toInt.toNat

/-- A positive process identifier, excluding special selectors such as zero. -/
def valid (pid : Nat) : Bool := 0 < pid && pid ≤ maxValue

theorem valid_iff (pid : Nat) : valid pid = true ↔ 0 < pid ∧ pid ≤ 2147483647 := by
  simp [valid, show maxValue = 2147483647 by rfl]

end Lutils.ProcessId
