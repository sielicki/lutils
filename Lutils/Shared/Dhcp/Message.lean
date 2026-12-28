-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Dhcp.Lease
import Lutils.Shared.Dhcp.Options

namespace Lutils.Dhcp

/-- Renewals and rebindings have the same DHCP fields. Only transport
metadata or the client's local state distinguishes the two. -/
inductive RequestMode where
  | selecting | rebooting | extending
  deriving DecidableEq, BEq

/-- RFC 2131 Table 4. Arguments are nonzero ciaddr and presence of
options 50 and 54, respectively. All other combinations are invalid. -/
def requestMode : Bool → Bool → Bool → Option RequestMode
  | false, true, true => some .selecting
  | false, true, false => some .rebooting
  | true, false, false => some .extending
  | _, _, _ => none

theorem selecting_iff (c r s : Bool) :
    requestMode c r s = some .selecting ↔ c = false ∧ r = true ∧ s = true := by
  cases c <;> cases r <;> cases s <;> decide

theorem rebooting_iff (c r s : Bool) :
    requestMode c r s = some .rebooting ↔ c = false ∧ r = true ∧ s = false := by
  cases c <;> cases r <;> cases s <;> decide

theorem extending_iff (c r s : Bool) :
    requestMode c r s = some .extending ↔ c = true ∧ r = false ∧ s = false := by
  cases c <;> cases r <;> cases s <;> decide

def IPv4.specified (ip : IPv4) : Bool := ip != .zero && ip != .broadcast

namespace Parameters

def mode (p : Parameters) (h : Header) : Option RequestMode :=
  requestMode (h.ciaddr != .zero) p.requested.isSome p.server.isSome

def noLease (p : Parameters) : Bool := p.duration.isNone && p.t1.isNone && p.t2.isNone

def offersLease (p : Parameters) : Bool :=
  p.duration.any fun n => (Schedule.make 0 n p.t1 p.t2).isSome

/-- RFC 2131 Tables 3 and 5, with relayed requests permitted. A zero yiaddr
in an ACK is the parameter-only response to INFORM and cannot grant a lease. -/
def appropriate (p : Parameters) (h : Header) : Bool :=
  let client := decide (h.yiaddr = .zero) && decide (h.siaddr = .zero)
  let reply := h.hops == 0 && h.secs == 0 && p.server.isSome &&
    p.requested.isNone && p.requestList.isNone && p.maximum.isNone
  let finalRequest := client && p.server.isSome && p.noLease && h.secs == 0 && !h.broadcast
  match p.kind with
  | .discover => client && h.ciaddr == .zero && p.server.isNone
  | .request => client && (p.mode h).isSome
  | .decline => finalRequest && h.ciaddr == .zero && p.requested.isSome
  | .release => finalRequest && h.ciaddr.specified && p.requested.isNone
  | .inform => client && h.ciaddr.specified && p.server.isNone && p.requested.isNone && p.noLease
  | .offer => reply && h.ciaddr == .zero && h.yiaddr.specified && p.offersLease
  | .ack => reply && (if h.yiaddr == .zero then p.noLease else h.yiaddr.specified && p.offersLease)
  | .nak => reply && p.noLease && h.ciaddr == .zero && h.yiaddr == .zero && h.siaddr == .zero

theorem request_iff (p : Parameters) (h : Header) (kind : p.kind = .request) :
    p.appropriate h = true ↔
      h.yiaddr = .zero ∧ h.siaddr = .zero ∧ (p.mode h).isSome = true := by
  simp [appropriate, kind, and_assoc]

theorem offer_requires_lease (p : Parameters) (h : Header) (kind : p.kind = .offer)
    (ok : p.appropriate h = true) : p.server.isSome = true ∧ p.offersLease = true := by
  simp only [appropriate, kind, Bool.and_eq_true] at ok
  grind

end Parameters

-- DECLINE, RELEASE and NAK all permit these options, including relay information.
private def terminalOptions : List UInt8 :=
  [OptionCode.messageType, OptionCode.serverId, OptionCode.message, OptionCode.clientId,
    OptionCode.relayAgent]

/-- Restrict terminal messages to their allowed options. -/
def allowed (k : Kind) (code : UInt8) : Bool :=
  match k with
  | .decline => code == OptionCode.requestedAddress || terminalOptions.contains code
  | .release => terminalOptions.contains code
  | .nak => code == OptionCode.vendorClass || terminalOptions.contains code
  | _ => true

private def ethernetHardwareType : UInt8 := 1
private def ethernetAddressBytes : UInt8 := 6

def inspect (p : Packet) : Option Parameters := do
  let xs := (← p.aggregate).all
  let params ← Parameters.parse xs
  guard (xs.all (fun f => allowed params.kind f.code))
  guard (p.header.hlen != 0 || params.clientId.isSome)
  guard (p.header.htype != ethernetHardwareType || p.header.hlen == 0 ||
    p.header.hlen == ethernetAddressBytes)
  guard (p.header.ciaddr != .broadcast)
  guard (!(params.requested.any fun ip => !ip.specified))
  guard (!(params.server.any fun ip => !ip.specified))
  return params

private def maxDatagramBytes : Nat := UInt16.size - 1
private def minIPv4HeaderBytes : Nat := 20
private def udpHeaderBytes : Nat := 8

/-- IPv4's 16-bit total length includes both headers and the DHCP payload. -/
def maxPayload : Nat := maxDatagramBytes - (minIPv4HeaderBytes + udpHeaderBytes)

/-- DHCP-specific validation is separate from lossless Packet decoding. -/
structure Message where
  packet : Packet
  params : Parameters
  decoded : inspect packet = some params
  fits : packet.encode.length ≤ maxPayload
  hardware : packet.header.hlen.toNat ≤ hardwareCapacity
  direction : packet.header.op = params.kind.op
  valid : params.appropriate packet.header = true

namespace Message

def check (p : Packet) : Option Message :=
  match hp : inspect p with
  | none => none
  | some params =>
    if h : p.encode.length ≤ maxPayload ∧ p.header.hlen.toNat ≤ hardwareCapacity ∧
        p.header.op = params.kind.op ∧ params.appropriate p.header = true then
      some ⟨p, params, hp, h.1, h.2.1, h.2.2.1, h.2.2.2⟩
    else none

def encode (m : Message) : Bytes := m.packet.encode

def parse (bs : Bytes) : Option Message :=
  if bs.length ≤ maxPayload then (Packet.parse bs).bind check else none

theorem checked (m : Message) : check m.packet = some m := by
  rcases m with ⟨p, params, hp, size, hw, dir, ok⟩
  simp only [check]
  split
  · rename_i absent
    rw [hp] at absent
    contradiction
  · rename_i other parsed
    have eq := Option.some.inj (parsed.symm.trans hp)
    subst other
    simp [size, hw, dir, ok]

theorem roundtrip (m : Message) : parse m.encode = some m := by
  simp [parse, encode, m.fits, Packet.roundtrip, m.checked]

theorem parse_iff (bs : Bytes) (m : Message) : parse bs = some m ↔ bs = m.encode := by
  constructor
  · intro ok
    unfold parse at ok
    split at ok
    · cases h : Packet.parse bs with
      | none => simp [h] at ok
      | some p =>
        rw [h] at ok
        change check p = some m at ok
        unfold check at ok
        split at ok
        · contradiction
        · split at ok
          · cases ok
            exact (Packet.parse_iff bs p).mp h
          · contradiction
    · contradiction
  · rintro rfl
    exact m.roundtrip

theorem wire_bounds (bs : Bytes) (m : Message) (ok : parse bs = some m) :
    241 ≤ bs.length ∧ bs.length ≤ maxPayload := by
  rw [(parse_iff bs m).mp ok]
  exact ⟨Packet.minimum _ _ m.packet.roundtrip, m.fits⟩

theorem server_iff (m : Message) : m.packet.header.op = 2 ↔
    m.params.kind = .offer ∨ m.params.kind = .ack ∨ m.params.kind = .nak := by
  rw [m.direction, Kind.reply_iff]

end Message
end Lutils.Dhcp

namespace Lutils.Dhcp.Vectors

private def allowedCodes (kind : Kind) : List UInt8 :=
  ((List.range UInt8.size).map UInt8.ofNat).filter (allowed kind)

#guard allowedCodes .decline == [50, 53, 54, 56, 61, 82]
#guard allowedCodes .release == [53, 54, 56, 61, 82]
#guard allowedCodes .nak == [53, 54, 56, 60, 61, 82]

-- Independent wire vectors. No encoder or packet constructors are used.
private def requestHead : Bytes :=
  [1, 1, 6, 0, 0x39, 0x03, 0xf3, 0x26, 0, 7, 128, 0] ++ List.replicate 16 0 ++
    [2, 0, 94, 16, 0, 1] ++ List.replicate 202 0 ++ [99, 130, 83, 99]

private def discover : Bytes :=
  requestHead ++ [53, 1, 1, 0, 55, 3, 1, 3, 6, 61, 7, 1, 2, 0, 94, 16, 0, 1,
    201, 3, 0, 255, 0, 255] ++ List.replicate 36 0

#guard discover.length == 300
#guard maxPayload == 65507
#guard (Message.parse discover).any fun m =>
  let h := m.packet.header
  h.xid == 0x3903f326 && h.secs == 7 && h.broadcast && h.hardware == [2, 0, 94, 16, 0, 1] &&
    m.params.kind == .discover && m.params.requestList == some [1, 3, 6] &&
    lookup 201 m.packet.options.fragments == some [0, 255, 0] && m.encode == discover

#guard (Message.parse (requestHead ++ [53, 1, 1, 54, 4, 192, 0, 2, 1, 255])).isNone
#guard (Message.parse (requestHead ++ [53, 1, 2, 255])).isNone
#guard (Message.parse (requestHead ++ [53, 1, 3, 54, 4, 192, 0, 2, 1, 255])).isNone
#guard (Message.parse (requestHead ++ [53, 1, 3, 50, 4, 192, 0, 2, 33, 255])).isSome
#guard (Message.parse ([1, 1, 5] ++ discover.drop 3)).isNone
#guard (Message.parse ([1, 2, 5] ++ discover.drop 3)).isSome
#guard (Message.parse ([1, 1, 17] ++ discover.drop 3)).isNone
#guard (Message.parse ([2] ++ discover.drop 1)).isNone
#guard (Message.parse (discover.take 263)).isNone
#guard (Message.parse (discover ++ [255])).isNone

-- The address in option 6 is split across all three fields. Physical
-- sname/file order differs from interpretation order.
private def replyHead : Bytes :=
  [2, 1, 6, 0, 0x39, 0x03, 0xf3, 0x26, 0, 0, 128, 0, 0, 0, 0, 0, 192, 0, 2, 33,
    192, 0, 2, 2, 192, 0, 2, 254, 2, 0, 94, 16, 0, 1] ++ List.replicate 10 0

private def offer : Bytes :=
  replyHead ++ [6, 1, 53, 255] ++ List.replicate 60 0 ++
    [6, 2, 0, 2, 255] ++ List.replicate 123 0 ++
    [99, 130, 83, 99, 53, 1, 2, 52, 1, 3, 6, 1, 192,
      54, 4, 192, 0, 2, 1, 51, 4, 0, 0, 14, 16, 255]

#guard (Message.parse offer).any fun m =>
  m.params.kind == .offer && m.params.duration == some 3600 &&
    m.params.dns == some [⟨192, 0, 2, 53⟩] && m.packet.header.yiaddr == ⟨192, 0, 2, 33⟩ &&
    m.packet.header.siaddr == ⟨192, 0, 2, 2⟩ && m.packet.header.giaddr == ⟨192, 0, 2, 254⟩ &&
    m.encode == offer
#guard (Message.parse (replyHead ++ List.replicate 64 0 ++ offer.drop 108)).isNone
#guard (Message.parse (replyHead ++ [6, 64] ++ offer.drop 46)).isNone
#guard (Message.parse (replyHead ++ [255, 1] ++ offer.drop 46)).isNone
#guard (Message.parse (offer.take 255 ++ [255])).isNone

end Lutils.Dhcp.Vectors
