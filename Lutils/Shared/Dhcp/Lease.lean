-- SPDX-License-Identifier: Apache-2.0
namespace Lutils.Dhcp

def infiniteLease : UInt32 := 0xffffffff
def retryFloorMs : Nat := 60000
def backoffCapMs : Nat := 64000
def conflictWaitMs : Nat := 10000

/-- All local times are monotonic milliseconds. DHCP supplies seconds.
Use unbounded arithmetic even for the last finite 32-bit lease time. -/
structure Deadlines where
  sent : Nat
  renew : Nat
  rebind : Nat
  expire : Nat
  positive : sent < renew
  ordered : renew < rebind
  bounded : rebind < expire
  deriving DecidableEq

inductive Schedule where
  | forever
  | finite (times : Deadlines)
  deriving DecidableEq

inductive Phase where
  | bound | renewing | rebinding | expired
  deriving DecidableEq, BEq

namespace Schedule

/-- RFC 2131 §4.4.5. Measure from transmission of DHCPREQUEST. The defaults
are exact even for a one-second lease. Reject inconsistent explicit timers.
The infinity sentinel has no finite deadlines and ignores timer hints. -/
def make (sent : Nat) (duration : UInt32) (t1 t2 : Option UInt32) : Option Schedule :=
  if duration = infiniteLease then some .forever
  else
    let renew := sent + (t1.map (·.toNat * 1000)).getD (duration.toNat * 500)
    let rebind := sent + (t2.map (·.toNat * 1000)).getD (duration.toNat * 875)
    let expire := sent + duration.toNat * 1000
    if h : sent < renew ∧ renew < rebind ∧ rebind < expire then
      some (.finite ⟨sent, renew, rebind, expire, h.1, h.2.1, h.2.2⟩)
    else none

theorem forever_iff (sent : Nat) (n : UInt32) (a b : Option UInt32) :
    make sent n a b = some .forever ↔ n = infiniteLease := by
  simp only [make]
  split
  · simp_all
  · split <;> simp_all

theorem exact_expiration (sent : Nat) (n : UInt32) (a b : Option UInt32) (d : Deadlines)
    (ok : make sent n a b = some (.finite d)) :
    d.sent = sent ∧ d.expire = sent + n.toNat * 1000 ∧ n ≠ infiniteLease := by
  simp only [make] at ok
  split at ok
  · simp at ok
  · rename_i hn
    split at ok
    · cases ok
      exact ⟨rfl, rfl, hn⟩
    · contradiction

theorem defaults (sent : Nat) (n : UInt32) (pos : 0 < n.toNat) (finite : n ≠ infiniteLease) :
    ∃ d : Deadlines, make sent n none none = some (.finite d) ∧
      d.renew = sent + n.toNat * 500 ∧ d.rebind = sent + n.toNat * 875 ∧
      d.expire = sent + n.toNat * 1000 := by
  simp only [make, ite_eq_right finite, Option.map, Option.getD]
  split
  · exact ⟨_, rfl, rfl, rfl, rfl⟩
  · omega

def phase (now : Nat) : Schedule → Phase
  | .forever => .bound
  | .finite d =>
    if now < d.renew then .bound
    else if now < d.rebind then .renewing
    else if now < d.expire then .rebinding
    else .expired

theorem bound_iff (now : Nat) (d : Deadlines) :
    phase now (.finite d) = .bound ↔ now < d.renew := by
  simp only [phase]
  repeat' split
  all_goals simp_all

theorem renewing_iff (now : Nat) (d : Deadlines) :
    phase now (.finite d) = .renewing ↔ d.renew ≤ now ∧ now < d.rebind := by
  simp only [phase]
  repeat' split
  all_goals simp <;> omega

theorem rebinding_iff (now : Nat) (d : Deadlines) :
    phase now (.finite d) = .rebinding ↔ d.rebind ≤ now ∧ now < d.expire := by
  have := d.ordered
  simp only [phase]
  repeat' split
  all_goals simp <;> omega

theorem expired_iff (now : Nat) (d : Deadlines) :
    phase now (.finite d) = .expired ↔ d.expire ≤ now := by
  have h₁ := d.ordered
  have h₂ := d.bounded
  simp only [phase]
  repeat' split
  all_goals simp <;> omega

theorem expired_stays (s : Schedule) (a b : Nat) (later : a ≤ b) (h : phase a s = .expired) :
    phase b s = .expired := by
  cases s with
  | forever => contradiction
  | finite d => exact (expired_iff b d).mpr (Nat.le_trans ((expired_iff a d).mp h) later)

end Schedule

/-- RFC 2131 §4.4.5. Wait half the remaining interval, with a 60-second
floor. Never let a retry timer postpone the next phase transition. -/
def retryAt (now deadline : Nat) : Nat :=
  min deadline (now + max retryFloorMs ((deadline - now) / 2))

theorem retry_bounds (now deadline : Nat) (early : now < deadline) :
    now < retryAt now deadline ∧ retryAt now deadline ≤ deadline := by
  unfold retryAt retryFloorMs
  omega

theorem retry_last_minute (now deadline : Nat) (short : deadline ≤ now + retryFloorMs) :
    retryAt now deadline = deadline := by
  unfold retryAt
  omega

/-- RFC 2131 §4.1 acquisition backoff. A caller supplies a fresh uniform
sample in 0..2000 to apply ±1 second of jitter before the 64-second cap. -/
def backoff (attempt : Nat) (sample : Fin 2001) : Nat :=
  min backoffCapMs (4000 * 2 ^ min attempt 4 - 1000 + sample.val)

theorem backoff_bounds (attempt : Nat) (sample : Fin 2001) :
    3000 ≤ backoff attempt sample ∧ backoff attempt sample ≤ backoffCapMs := by
  have h : 0 < 2 ^ min attempt 4 := Nat.pow_pos (by decide)
  unfold backoff backoffCapMs
  omega

#guard Schedule.make 10 0 none none = none
#guard Schedule.make 10 0xffffffff (some 1) (some 2) = some .forever
#guard Schedule.make 10 100 (some 90) (some 90) = none
#guard Schedule.make 10 100 (some 90) (some 100) = none
#guard Schedule.make 10 100 (some 90) none = none
#guard (Schedule.make 4000 1 none none).any fun s =>
  [4499, 4500, 4874, 4875, 4999, 5000].map (Schedule.phase · s) ==
    [.bound, .renewing, .renewing, .rebinding, .rebinding, .expired]
#guard (Schedule.make 4294967296 0xfffffffe none none).any fun s =>
  Schedule.phase (4294967296 + 4294967294 * 1000 - 1) s == .rebinding
#guard retryAt 50 200050 == 100050
#guard retryAt 50 90050 == 60050
#guard retryAt 50 1050 == 1050
#guard backoff 0 0 == 3000 && backoff 0 2000 == 5000 && backoff 5000 1000 == 64000

end Lutils.Dhcp
