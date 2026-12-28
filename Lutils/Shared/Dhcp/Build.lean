-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Dhcp.Message

namespace Lutils.Dhcp

/-- Build a known option from its logical payload, allowing long values.
The constant code checks are discharged at each call site. -/
def emit (code : UInt8) (v : Option Bytes)
    (hp : code ≠ OptionCode.pad := by decide)
    (he : code ≠ OptionCode.endMarker := by decide) : List Fragment :=
  match v with
  | none => []
  | some bs => fragment code hp he bs

theorem emit_lookup (c : UInt8) (bs : Option Bytes) (hp : c ≠ 0) (he : c ≠ 255) :
    lookup c (emit c bs hp he) = bs := by
  cases bs with
  | none => rfl
  | some v => exact lookup_fragment c hp he v

def Parameters.fragments (p : Parameters) : List Fragment :=
  emit OptionCode.messageType (some [p.kind.code]) ++
  emit OptionCode.subnetMask (p.subnet.map Codec.ip.put) ++
  emit OptionCode.router (p.routers.map (·.flatMap Codec.ip.put)) ++
  emit OptionCode.dnsServers (p.dns.map (·.flatMap Codec.ip.put)) ++
  emit OptionCode.hostName p.host ++
  emit OptionCode.domainName p.domain ++
  emit OptionCode.broadcastAddress (p.broadcast.map Codec.ip.put) ++
  emit OptionCode.ntpServers (p.ntp.map (·.flatMap Codec.ip.put)) ++
  emit OptionCode.requestedAddress (p.requested.map Codec.ip.put) ++
  emit OptionCode.leaseTime (p.duration.map Codec.word32.put) ++
  emit OptionCode.serverId (p.server.map Codec.ip.put) ++
  emit OptionCode.requestList p.requestList ++
  emit OptionCode.message p.message ++
  emit OptionCode.maximumSize (p.maximum.map Codec.word16.put) ++
  emit OptionCode.renewalTime (p.t1.map Codec.word32.put) ++
  emit OptionCode.rebindingTime (p.t2.map Codec.word32.put) ++
  emit OptionCode.vendorClass p.vendorClass ++
  emit OptionCode.clientId p.clientId ++
  emit OptionCode.tftpServerName p.tftp ++
  emit OptionCode.bootfileName p.bootfile

private def minimumBootpBytes : Nat := 300
private def minimumFieldBytes : Nat := minimumBootpBytes - Packet.leading.width

/-- Fill to the traditional 300-byte BOOTP minimum when sending.
Never truncate options or require that minimum when receiving. -/
def sendingField (xs : List Fragment) : Field :=
  let items := xs.map Item.tlv
  let used := (Field.body items).length + 1 -- Include the end marker.
  ⟨items, minimumFieldBytes - used⟩

theorem sending_size (xs : List Fragment) :
    (sendingField xs).encode.length = max 60 ((Field.body (xs.map Item.tlv)).length + 1) := by
  simp only [Field.size, sendingField, show minimumFieldBytes = 60 by rfl]
  omega

theorem sending_preserves (xs : List Fragment) : (sendingField xs).fragments = xs := by
  simp only [sendingField, Field.fragments]
  induction xs with
  | nil => rfl
  | cons x xs ih => exact congrArg (List.cons x) ih

/-- Build a fresh message, without option overload. Forward an existing
Message with Message.encode to preserve unknown options and layout. -/
def Message.build (h : Header) (p : Parameters) : Option Message :=
  Message.check ⟨h, sendingField p.fragments⟩

inductive Destination where
  | relay (address : IPv4)
  | broadcast
  | unicast (address : IPv4)
  | link (address : IPv4) (hardware : Bytes)
  deriving DecidableEq

def serverPort : UInt16 := 67
def clientPort : UInt16 := 68

def Destination.port : Destination → UInt16
  | .relay _ => serverPort
  | _ => clientPort

/-- RFC 2131 §4.1. Use the *request* header for routing a server reply. -/
def destination (h : Header) (kind : Kind) (yiaddr : IPv4) : Destination :=
  if h.giaddr ≠ .zero then .relay h.giaddr
  else if kind = .nak then .broadcast
  else if h.ciaddr ≠ .zero then .unicast h.ciaddr
  else if h.broadcast || h.hardware.isEmpty then .broadcast
  else .link yiaddr h.hardware

theorem relay_first (h : Header) (k : Kind) (ip : IPv4) (relayed : h.giaddr ≠ .zero) :
    destination h k ip = .relay h.giaddr ∧ (destination h k ip).port = serverPort := by
  simp [destination, relayed, Destination.port]

theorem nak_broadcast (h : Header) (ip : IPv4) (direct : h.giaddr = .zero) :
    destination h .nak ip = .broadcast := by
  simp [destination, direct]

theorem configured_unicast (h : Header) (k : Kind) (ip : IPv4) (direct : h.giaddr = .zero)
    (positive : k ≠ .nak) (configured : h.ciaddr ≠ .zero) :
    destination h k ip = .unicast h.ciaddr := by
  simp [destination, direct, positive, configured]

/-- A client supplies its own identity, clock and transaction identifiers. -/
structure Client where
  htype : UInt8
  address : Bytes
  id : Option Bytes := none
  requestList : Option Bytes := none
  broadcast : Bool := false

structure Transmission where
  kind : Kind
  xid : UInt32
  target : IPv4 := .broadcast
  source : IPv4 := .zero
  requested : Option IPv4 := none
  server : Option IPv4 := none
  deriving DecidableEq

/-- The caller can supply the elapsed seconds for a retransmission. DECLINE
and RELEASE always carry zero secs and zero flags. -/
def Transmission.build (t : Transmission) (c : Client) (secs : UInt16 := 0) : Option Message := do
  let n := c.address.length
  if fits : n ≤ hardwareCapacity then
    let final := t.kind == .decline || t.kind == .release
    let chaddr : Fixed hardwareCapacity :=
      ⟨c.address ++ List.replicate (hardwareCapacity - n) 0, by
        rw [List.length_append, List.length_replicate]
        change n + (hardwareCapacity - n) = hardwareCapacity
        omega⟩
    let h : Header := {
      op := bootRequest, htype := c.htype, hlen := UInt8.ofNat n, xid := t.xid,
      secs := if final then 0 else secs, ciaddr := t.source, chaddr,
      flags := if c.broadcast && !final && t.source == .zero then broadcastFlag else 0 }
    Message.build h {
      kind := t.kind, requested := t.requested, server := t.server,
      clientId := c.id, requestList := if final then none else c.requestList }
  else none

private def testClient : Client :=
  { htype := 1, address := [2, 1, 2, 3, 4, 5], id := some [0, 1], requestList := some [1, 3, 6] }

#guard ((Transmission.mk .discover 99 .broadcast .zero none none).build testClient).any fun m =>
  m.encode.length == 300 && m.params.requestList == some [1, 3, 6] && m.params.clientId == testClient.id
#guard ((Transmission.mk .request 99 .broadcast .zero none none).build testClient).isNone
#guard ((Transmission.mk .inform 99 .broadcast ⟨192, 0, 2, 1⟩ none none).build testClient).isSome
#guard ((Transmission.mk .discover 99 .broadcast .zero none none).build
  { testClient with address := List.replicate 17 1 }).isNone

end Lutils.Dhcp
