-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TimeUnits

namespace Lutils.Dhcp
open TimeUnits

def infiniteLease : UInt32 := 0xffffffff
def retryFloorMs : Nat := secondsPerMinute * millisPerSecond

/-- RFC 2131 §4.4.1 delays rediscovery after DHCPDECLINE by at least ten seconds. -/
def conflictWaitMs : Nat := 10 * millisPerSecond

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

private def toMillis (seconds : UInt32) : Nat := seconds.toNat * millisPerSecond

-- T1 and T2 default to 1/2 and 7/8 of the lease. Scale one second
-- before multiplying so even an odd duration loses no precision.
private def renewalMsPerSecond : Nat := millisPerSecond / 2
private def rebindingMsPerSecond : Nat := 7 * millisPerSecond / 8

private def timerMs (duration : UInt32) (rate : Nat) (hint : Option UInt32) : Nat :=
  (hint.map toMillis).getD (duration.toNat * rate)

/-- RFC 2131 §4.4.5. Measure from transmission of DHCPREQUEST. The defaults
are exact even for a one-second lease. Reject inconsistent explicit timers.
The infinity sentinel has no finite deadlines and ignores timer hints. -/
def make (sent : Nat) (duration : UInt32) (t1 t2 : Option UInt32) : Option Schedule :=
  if duration = infiniteLease then some .forever
  else
    let renew := sent + timerMs duration renewalMsPerSecond t1
    let rebind := sent + timerMs duration rebindingMsPerSecond t2
    let expire := sent + toMillis duration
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
  let renew := sent + timerMs n renewalMsPerSecond none
  let rebind := sent + timerMs n rebindingMsPerSecond none
  let expire := sent + toMillis n
  have valid : sent < renew ∧ renew < rebind ∧ rebind < expire := by
    change sent < sent + n.toNat * 500 ∧
      sent + n.toNat * 500 < sent + n.toNat * 875 ∧
      sent + n.toNat * 875 < sent + n.toNat * 1000
    omega
  refine ⟨⟨sent, renew, rebind, expire, valid.1, valid.2.1, valid.2.2⟩, ?_, rfl, rfl, rfl⟩
  simp only [make, ite_eq_right finite]
  rw [dite_eq_left valid]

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
  unfold retryAt retryFloorMs secondsPerMinute millisPerSecond
  omega

theorem retry_last_minute (now deadline : Nat) (short : deadline ≤ now + retryFloorMs) :
    retryAt now deadline = deadline := by
  unfold retryAt
  omega

private def initialBackoffMs : Nat := 4 * millisPerSecond
private def maxDoublings : Nat := 4
def backoffCapMs : Nat := 64 * millisPerSecond

/-- The base interval reaches the cap after four doublings. Bound the
exponent before computing the power, even for a huge attempt number. -/
private def baseDelayMs (attempt : Nat) : Nat :=
  initialBackoffMs * 2 ^ min attempt maxDoublings

-- Both endpoints of the ±1 second jitter window are possible.
abbrev JitterSample := Fin (2 * millisPerSecond + 1)

/-- RFC 2131 §4.1 acquisition backoff. A caller supplies a fresh uniform
sample in 0..2000. Apply the jitter before the 64-second cap. -/
def backoff (attempt : Nat) (sample : JitterSample) : Nat :=
  min backoffCapMs (baseDelayMs attempt - millisPerSecond + sample.val)

theorem backoff_bounds (attempt : Nat) (sample : Fin 2001) :
    3000 ≤ backoff attempt sample ∧ backoff attempt sample ≤ backoffCapMs := by
  have h : 0 < 2 ^ min attempt maxDoublings := Nat.pow_pos (by decide)
  unfold backoff baseDelayMs initialBackoffMs backoffCapMs millisPerSecond
  omega

#guard Schedule.make 10 0 none none = none
#guard Schedule.make 10 0xffffffff (some 1) (some 2) = some .forever
#guard Schedule.make 10 100 (some 90) (some 90) = none
#guard Schedule.make 10 100 (some 90) (some 100) = none
#guard Schedule.make 10 100 (some 90) none = none
#guard (Schedule.make 4000 1 none none).any fun s =>
  [4499, 4500, 4874, 4875, 4999, 5000].map (Schedule.phase · s) ==
    [.bound, .renewing, .renewing, .rebinding, .rebinding, .expired]
#guard (Schedule.make 10 8 (some 3) (some 6)).any fun s =>
  [3009, 3010, 6009, 6010, 8010].map (Schedule.phase · s) ==
    [.bound, .renewing, .renewing, .rebinding, .expired]
#guard (Schedule.make 4294967296 0xfffffffe none none).any fun s =>
  Schedule.phase (4294967296 + 4294967294 * 1000 - 1) s == .rebinding
#guard retryAt 50 200050 == 100050
#guard retryAt 50 90050 == 60050
#guard retryAt 50 1050 == 1050
#guard backoff 0 0 == 3000 && backoff 0 2000 == 5000 && backoff 5000 1000 == 64000
#guard backoff 3 1000 == 32000 && backoff 4 0 == 63000 && backoff 4 2000 == 64000

end Lutils.Dhcp
