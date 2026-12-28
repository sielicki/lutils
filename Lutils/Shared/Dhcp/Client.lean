-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Dhcp.Build

namespace Lutils.Dhcp

structure Binding where
  ip : IPv4
  server : IPv4
  schedule : Schedule
  deriving DecidableEq

/-- REQUEST has four origins. Preserve the existing lease during extension. -/
inductive Attempt where
  | select (address server : IPv4)
  | reboot (address : IPv4)
  | renew (old : Binding)
  | rebind (old : Binding)
  deriving DecidableEq

namespace Attempt

def address : Attempt → IPv4
  | .select ip _ | .reboot ip => ip
  | .renew old | .rebind old => old.ip

def previous : Attempt → Option Binding
  | .renew old | .rebind old => some old
  | _ => none

def accepts (server : IPv4) : Attempt → Bool
  | .select _ expected => decide (server = expected)
  | .renew old => decide (server = old.server)
  | .reboot _ | .rebind _ => true

def request (xid : UInt32) : Attempt → Transmission
  | .select ip server => { kind := .request, xid, requested := some ip, server := some server }
  | .reboot ip => { kind := .request, xid, requested := some ip }
  | .renew old => { kind := .request, xid, source := old.ip, target := old.server }
  | .rebind old => { kind := .request, xid, source := old.ip }

theorem request_xid (a : Attempt) (xid : UInt32) : (a.request xid).xid = xid := by
  cases a <;> rfl

theorem extension_fields (a : Attempt) (old : Binding) (xid : UInt32)
    (extending : a.previous = some old) :
    (a.request xid).source = old.ip ∧ (a.request xid).requested = none ∧
    (a.request xid).server = none := by
  cases a <;> simp [previous] at extending <;> subst old <;> simp [request]

theorem renewal_server (old : Binding) (server : IPv4) :
    accepts server (.renew old) = true ↔ server = old.server := by
  simp [accepts]

end Attempt

inductive State where
  | init
  | selecting (xid : UInt32)
  | requesting (xid : UInt32) (sent : Nat) (attempt : Attempt)
  | probing (lease : Binding)
  | bound (lease : Binding)
  | waiting (restart : Nat)
  deriving DecidableEq

inductive Effect where
  | quiet
  | send (t : Transmission)
  | probe (ip : IPv4)
  | install (lease : Binding)
  | stop
  | release (t : Transmission)
  deriving DecidableEq

abbrev Transition := State × Effect

namespace State

def expected : State → Option UInt32
  | .selecting xid | .requesting xid _ _ => some xid
  | _ => none

def installed : State → Option Binding
  | .bound lease => some lease
  | .requesting _ _ a => a.previous
  | _ => none

/-- Never expose a tentative or expired address, even if the event loop
has not yet delivered the timer event. -/
def current (s : State) (now : Nat) : Option Binding :=
  match s.installed with
  | none => none
  | some lease => if lease.schedule.phase now = .expired then none else some lease

theorem current_iff (s : State) (now : Nat) (l : Binding) :
    s.current now = some l ↔ s.installed = some l ∧ l.schedule.phase now ≠ .expired := by
  constructor
  · intro ok
    unfold current at ok
    split at ok
    · contradiction
    · rename_i old eq
      split at ok
      · contradiction
      · rename_i live
        cases ok
        exact ⟨eq, live⟩
  · rintro ⟨eq, live⟩
    simp [current, eq, live]

theorem no_expired (s : State) (now : Nat) (l : Binding) (ok : s.current now = some l) :
    l.schedule.phase now ≠ .expired := ((current_iff s now l).mp ok).2

def beginRequest (now : Nat) (xid : UInt32) (a : Attempt) : Transition :=
  (.requesting xid now a, .send (a.request xid))

def start (now : Nat) (xid : UInt32) (remembered : Option IPv4 := none) : Transition :=
  match remembered with
  | none => (.selecting xid, .send { kind := .discover, xid })
  | some ip => beginRequest now xid (.reboot ip)

/-- Only issue an extension on crossing a deadline. A late timer can
jump directly to REBINDING or expiration. -/
def tick (s : State) (now : Nat) (xid : UInt32) : Transition :=
  match s with
  | .bound l =>
    match l.schedule.phase now with
    | .bound => (s, .quiet)
    | .renewing => beginRequest now xid (.renew l)
    | .rebinding => beginRequest now xid (.rebind l)
    | .expired => (.init, .stop)
  | .requesting _ _ (.renew l) =>
    match l.schedule.phase now with
    | .expired => (.init, .stop)
    | .rebinding => beginRequest now xid (.rebind l)
    | _ => (s, .quiet)
  | .requesting _ _ (.rebind l) =>
    if l.schedule.phase now = .expired then (.init, .stop) else (s, .quiet)
  | .probing l =>
    if l.schedule.phase now = .expired then (.init, .quiet) else (s, .quiet)
  | .waiting restart => if restart ≤ now then start now xid else (s, .quiet)
  | _ => (s, .quiet)

theorem expire_bound (l : Binding) (now : Nat) (xid : UInt32) (h : l.schedule.phase now = .expired) :
    tick (.bound l) now xid = (.init, .stop) := by
  simp [tick, h]

theorem expire_pending (l : Binding) (sent now : Nat) (prev xid : UInt32)
    (h : l.schedule.phase now = .expired) :
    tick (.requesting prev sent (.renew l)) now xid = (.init, .stop) ∧
    tick (.requesting prev sent (.rebind l)) now xid = (.init, .stop) := by
  simp [tick, h]

theorem rebind_due (l : Binding) (sent now : Nat) (prev xid : UInt32)
    (h : l.schedule.phase now = .rebinding) :
    tick (.requesting prev sent (.renew l)) now xid = beginRequest now xid (.rebind l) := by
  simp [tick, h]

/-- Discard a delayed ACK that would already have expired by receipt.
First acquisition needs probing. -/
def grant (a : Attempt) (now : Nat) (server : IPv4) (schedule : Schedule) : Option Transition :=
  if schedule.phase now = .expired then none
  else
    let lease : Binding := ⟨a.address, server, schedule⟩
    if a.previous.isSome then some (.bound lease, .install lease)
    else some (.probing lease, .probe lease.ip)

theorem grant_live (a : Attempt) (now : Nat) (server : IPv4) (schedule : Schedule)
    (out : Transition) (ok : grant a now server schedule = some out) :
    schedule.phase now ≠ .expired := by
  intro expired
  simp [grant, expired] at ok

theorem initial_probe (a : Attempt) (now : Nat) (server : IPv4) (schedule : Schedule)
    (initial : a.previous = none) (live : schedule.phase now ≠ .expired) :
    grant a now server schedule =
      some (.probing ⟨a.address, server, schedule⟩, .probe a.address) := by
  simp [grant, initial, live]

theorem extension_keeps_address (a : Attempt) (old : Binding) (now : Nat) (server : IPv4)
    (schedule : Schedule) (extending : a.previous = some old) (live : schedule.phase now ≠ .expired) :
    grant a now server schedule =
      some (.bound ⟨old.ip, server, schedule⟩, .install ⟨old.ip, server, schedule⟩) := by
  cases a <;> simp [Attempt.previous] at extending <;> subst old <;>
    simp [grant, Attempt.previous, Attempt.address, live]

/-- Require the requested yiaddr and either zero or the original ciaddr. -/
def acknowledge (a : Attempt) (sent now : Nat) (server : IPv4) (m : Message) : Option Transition := do
  guard (m.packet.header.yiaddr == a.address)
  guard (m.packet.header.ciaddr == .zero || a.previous.any (·.ip == m.packet.header.ciaddr))
  let duration ← m.params.duration
  let schedule ← Schedule.make sent duration m.params.t1 m.params.t2
  grant a now server schedule

/-- First suitable offer wins. The outstanding transaction and identity
are checked by receive before this state-specific dispatcher runs. -/
def dispatch (s : State) (now : Nat) (m : Message) : Option Transition :=
  match m.params.server, s with
  | some server, .selecting xid =>
    if m.params.kind = .offer then some (beginRequest now xid (.select m.packet.header.yiaddr server))
    else none
  | some server, .requesting _ sent a =>
    if sent ≤ now ∧ a.accepts server = true then
      if m.params.kind = .nak then some (.init, .stop)
      else if a.previous.isSome && (s.current now).isNone then some (.init, .stop)
      else if m.params.kind = .ack then acknowledge a sent now server m
      else none
    else none
  | _, _ => none

theorem select_offer (xid : UInt32) (now : Nat) (m : Message) (server : IPv4)
    (offer : m.params.kind = .offer) (fromServer : m.params.server = some server) :
    dispatch (.selecting xid) now m =
      some (beginRequest now xid (.select m.packet.header.yiaddr server)) := by
  simp [dispatch, offer, fromServer]

theorem wrong_server (a : Attempt) (xid : UInt32) (sent now : Nat) (m : Message) (server : IPv4)
    (fromServer : m.params.server = some server) (other : a.accepts server = false) :
    dispatch (.requesting xid sent a) now m = none := by
  simp [dispatch, fromServer, other]

theorem nak_stops (a : Attempt) (xid : UInt32) (sent now : Nat) (m : Message) (server : IPv4)
    (nak : m.params.kind = .nak) (fromServer : m.params.server = some server)
    (accepted : a.accepts server = true) (later : sent ≤ now) :
    dispatch (.requesting xid sent a) now m = some (.init, .stop) := by
  simp [dispatch, nak, fromServer, accepted, later]

/-- Strict RFC 6842 peer policy, including presence of the echoed client ID.
Ignore the unused padding after the hardware address. -/
def receive (s : State) (c : Client) (now : Nat) (m : Message) : Transition :=
  let h := m.packet.header
  if s.expected = some h.xid ∧ c.htype = h.htype ∧ c.address = h.hardware ∧
      c.id = m.params.clientId then
    (s.dispatch now m).getD (s, .quiet)
  else (s, .quiet)

def input (s : State) (c : Client) (now : Nat) (bs : Bytes) : Transition :=
  match Message.parse bs with
  | none => (s, .quiet)
  | some m => s.receive c now m

theorem malformed (s : State) (c : Client) (now : Nat) (bs : Bytes)
    (bad : Message.parse bs = none) : s.input c now bs = (s, .quiet) := by
  simp [input, bad]

theorem wrong_xid (s : State) (c : Client) (now : Nat) (m : Message)
    (bad : s.expected ≠ some m.packet.header.xid) : s.receive c now m = (s, .quiet) := by
  simp [receive, bad]

theorem wrong_client (s : State) (c : Client) (now : Nat) (m : Message)
    (bad : c.id ≠ m.params.clientId) : s.receive c now m = (s, .quiet) := by
  simp [receive, bad]

theorem wrong_hardware (s : State) (c : Client) (now : Nat) (m : Message)
    (bad : c.address ≠ m.packet.header.hardware) : s.receive c now m = (s, .quiet) := by
  simp [receive, bad]

theorem bound_ignores (l : Binding) (c : Client) (now : Nat) (m : Message) :
    receive (.bound l) c now m = (.bound l, .quiet) :=
  wrong_xid _ _ _ _ (by simp [expected])

/-- Called only after the caller has checked the tentative address for conflicts. -/
def probeResult (s : State) (now : Nat) (xid : UInt32) (conflict : Bool) : Transition :=
  match s with
  | .probing l =>
    if l.schedule.phase now = .expired then (.init, .quiet)
    else if conflict then
      (.waiting (now + conflictWaitMs), .send {
        kind := .decline, xid, requested := some l.ip, server := some l.server })
    else (.bound l, .install l)
  | _ => (s, .quiet)

theorem conflict_wait (l : Binding) (now : Nat) (xid : UInt32)
    (live : l.schedule.phase now ≠ .expired) :
    (probeResult (.probing l) now xid true).1 = .waiting (now + conflictWaitMs) := by
  simp [probeResult, live]

theorem waiting_quiet (restart now : Nat) (xid : UInt32) (early : now < restart) :
    tick (.waiting restart) now xid = (.waiting restart, .quiet) := by
  simp [tick, Nat.not_le_of_gt early]

def release (s : State) (now : Nat) (xid : UInt32) : Transition :=
  match s.current now with
  | none => (.init, .stop)
  | some l =>
    (.init, .release { kind := .release, xid, source := l.ip, target := l.server, server := some l.server })

theorem release_forgets (s : State) (now : Nat) (xid : UInt32) :
    (s.release now xid).1.installed = none := by
  unfold release
  split <;> rfl

end State
end Lutils.Dhcp

namespace Lutils.Dhcp.Trace

private def client : Client :=
  { htype := 1, address := [2, 0, 94, 10, 0, 1], id := some [0, 99], broadcast := true }

private def ip : IPv4 := ⟨192, 0, 2, 11⟩
private def server : IPv4 := ⟨192, 0, 2, 1⟩
private def other : IPv4 := ⟨192, 0, 2, 2⟩

private def reply (kind : Kind) (xid : UInt32) (source : IPv4) (ciaddr : IPv4 := .zero) : Option Message :=
  Message.build {
    op := 2, xid, htype := 1, hlen := 6, ciaddr,
    yiaddr := if kind == .nak then .zero else ip,
    chaddr := ⟨[2, 0, 94, 10, 0, 1] ++ List.replicate 10 0, by decide⟩ }
    { kind, server := some source, clientId := client.id,
      duration := if kind == .nak then none else some 8 }

-- Drive the actual wire decoder through acquisition, conflict detection,
-- renewal, rebinding to another server and loss of the previous lease.
private def exchange : Option Unit := do
  let (selecting, .send discover) := State.start 0 42 | none
  guard ((← discover.build client).params.kind == .discover)
  let offer ← reply .offer 42 server
  let ack ← reply .ack 42 server
  let nak ← reply .nak 42 server
  guard (selecting.receive client 100 ack = (selecting, .quiet))
  guard (selecting.receive { client with id := none } 100 offer = (selecting, .quiet))
  let (asking, .send request) := selecting.input client 100 offer.encode | none
  let req ← request.build client
  guard (req.params.server == some server && req.params.requested == some ip)
  guard (req.packet.header.xid == 42 && req.packet.header.broadcast)
  guard (asking.receive client 120 nak = (.init, .stop))
  guard (asking.receive client 120 (← reply .nak 42 other) = (asking, .quiet))
  guard (asking.receive client 120 (← reply .ack 41 server) = (asking, .quiet))
  guard (asking.receive client 120 (← reply .ack 42 server other) = (asking, .quiet))
  guard (asking.receive client 8100 ack = (asking, .quiet))
  let (probing, .probe _) := asking.input client 140 ack.encode | none
  guard (probing.current 140).isNone
  let (.waiting untilTime, .send decline) := probing.probeResult 150 77 true | none
  guard (untilTime == 10150 && (← decline.build client).params.kind == .decline)
  let (active, .install old) := probing.probeResult 150 77 false | none
  guard (active.tick 4099 43 = (active, .quiet))
  let (renewing, .send renew) := active.tick 4100 43 | none
  guard (renew.target == server && (← renew.build client).packet.header.ciaddr == ip)
  guard (renewing.current 7099 = some old)
  guard (renewing.receive client 4200 (← reply .ack 43 other) = (renewing, .quiet))
  let (rebinding, .send rebind) := renewing.tick 7100 44 | none
  guard (rebind.target == .broadcast && (← rebind.build client).params.server.isNone)
  guard (rebinding.tick 8100 45 = (.init, .stop))
  guard (rebinding.current 8100).isNone
  let (extended, .install fresh) := rebinding.receive client 7200 (← reply .ack 44 other) | none
  guard (fresh.server == other && (extended.current 8100).isSome)
  let (.init, .release release) := extended.release 8200 46 | none
  guard (release.target == other && (← release.build client).params.kind == .release)
  let (rebooting, .send reboot) := State.start 9000 47 (some ip) | none
  guard ((← reboot.build client).params.server.isNone)
  let (.probing _, .probe _) := rebooting.receive client 9100 (← reply .ack 47 server) | none
  return ()

#guard exchange.isSome

end Lutils.Dhcp.Trace
