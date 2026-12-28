-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Dhcp.Packet

namespace Lutils.Dhcp

-- BOOTP header operations are distinct from the DHCP message type option.
def bootRequest : UInt8 := 1
def bootReply : UInt8 := 2

namespace OptionCode

def subnetMask : UInt8 := 1
def router : UInt8 := 3
def dnsServers : UInt8 := 6
def hostName : UInt8 := 12
def domainName : UInt8 := 15
def broadcastAddress : UInt8 := 28
def ntpServers : UInt8 := 42
def requestedAddress : UInt8 := 50
def leaseTime : UInt8 := 51
def messageType : UInt8 := 53
def serverId : UInt8 := 54
def requestList : UInt8 := 55
def message : UInt8 := 56
def maximumSize : UInt8 := 57
def renewalTime : UInt8 := 58
def rebindingTime : UInt8 := 59
def vendorClass : UInt8 := 60
def clientId : UInt8 := 61
def tftpServerName : UInt8 := 66
def bootfileName : UInt8 := 67
def relayAgent : UInt8 := 82

end OptionCode

inductive Kind where
  | discover | offer | request | decline | ack | nak | release | inform
  deriving DecidableEq, BEq

namespace Kind

def code : Kind → UInt8
  | .discover => 1
  | .offer => 2
  | .request => 3
  | .decline => 4
  | .ack => 5
  | .nak => 6
  | .release => 7
  | .inform => 8

def parse : Bytes → Option Kind
  | [1] => some .discover
  | [2] => some .offer
  | [3] => some .request
  | [4] => some .decline
  | [5] => some .ack
  | [6] => some .nak
  | [7] => some .release
  | [8] => some .inform
  | _ => none

def op : Kind → UInt8
  | .offer | .ack | .nak => bootReply
  | _ => bootRequest

theorem roundtrip (k : Kind) : parse [k.code] = some k := by
  cases k <;> decide

theorem unique {k l : Kind} (h : k.code = l.code) : k = l := by
  have eq := congrArg (fun c => parse [c]) h
  change parse [k.code] = parse [l.code] at eq
  rwa [roundtrip, roundtrip, Option.some.injEq] at eq

theorem reply_iff (k : Kind) : k.op = 2 ↔ k = .offer ∨ k = .ack ∨ k = .nak := by
  cases k <;> decide

end Kind

/-- The outer Option reports malformed data. Only the inner one can
represent absence. A malformed optional value never silently disappears. -/
def optionalValue (decode : Bytes → Option α) : Option Bytes → Option (Option α)
  | none => some none
  | some bs => (decode bs).map some

theorem optional_absent (decode : Bytes → Option α) (bs : Option Bytes) :
    optionalValue decode bs = some none ↔ bs = none := by
  cases bs with
  | none => simp [optionalValue]
  | some bytes => cases h : decode bytes <;> simp [optionalValue, h]

theorem optional_exact (c : Codec α) (bs : Option Bytes) (x : α) :
    optionalValue c.exact? bs = some (some x) ↔ bs = some (c.put x) := by
  cases bs with
  | none => simp [optionalValue]
  | some bytes =>
    have eq := c.exact_iff bytes x
    cases h : c.exact? bytes <;> simp [optionalValue, h, ← eq]

/-- Read complete IPv4 addresses only. Split TLVs have already been joined. -/
def readIPs : Bytes → List IPv4 → Option (List IPv4)
  | [], acc => some acc.reverse
  | a :: b :: c :: d :: rest, acc => readIPs rest (⟨a, b, c, d⟩ :: acc)
  | _, _ => none

def addresses : Bytes → Option (List IPv4)
  | [] => none
  | a :: rest => readIPs (a :: rest) []

theorem readIPs_encode (xs acc : List IPv4) :
    readIPs (xs.flatMap Codec.ip.put) acc = some (acc.reverse ++ xs) := by
  induction xs generalizing acc with
  | nil => simp [readIPs]
  | cons ip rest ih =>
    change readIPs (rest.flatMap Codec.ip.put) (ip :: acc) = _
    simpa [List.append_assoc] using ih (ip :: acc)

theorem addresses_roundtrip (first : IPv4) (rest : List IPv4) :
    addresses ((first :: rest).flatMap Codec.ip.put) = some (first :: rest) :=
  readIPs_encode (first :: rest) []

def atLeast (n : Nat) (bs : Bytes) : Option Bytes :=
  if n ≤ bs.length then some bs else none

private def nonemptyBytes := atLeast 1

-- A client identifier must include its type and at least one more octet.
private def clientIdBytes := atLeast 2

/-- Minimum value of the maximum DHCP message size option (RFC 2132 §9.10). -/
private def minimumAdvertisedSize : Nat := 576

def maxSize (bs : Bytes) : Option UInt16 :=
  match Codec.word16.exact? bs with
  | none => none
  | some n => if minimumAdvertisedSize ≤ n.toNat then some n else none

theorem maxSize_iff (bs : Bytes) (n : UInt16) :
    maxSize bs = some n ↔ bs = Codec.word16.put n ∧ 576 ≤ n.toNat := by
  rw [← Codec.exact_iff]
  constructor
  · intro ok
    unfold maxSize at ok
    split at ok
    · contradiction
    · rename_i m hm
      split at ok
      · rename_i valid
        cases ok
        exact ⟨hm, valid⟩
      · contradiction
  · rintro ⟨eq, valid⟩
    simp [maxSize, minimumAdvertisedSize, eq, valid]

/-- RFC 2132 §3.3 requires the subnet mask before any router addresses. -/
def maskFirst (xs : List Fragment) : Bool :=
  !(xs.any (·.code == OptionCode.subnetMask)) ||
    xs.findIdx (·.code == OptionCode.subnetMask) ≤ xs.findIdx (·.code == OptionCode.router)

/-- A typed view of common RFC 2132 options. Names and identifiers stay
octet strings. The underlying Packet retains every TLV, including extensions. -/
structure Parameters where
  kind : Kind
  subnet : Option IPv4 := none
  routers : Option (List IPv4) := none
  dns : Option (List IPv4) := none
  host : Option Bytes := none
  domain : Option Bytes := none
  broadcast : Option IPv4 := none
  ntp : Option (List IPv4) := none
  requested : Option IPv4 := none
  duration : Option UInt32 := none
  server : Option IPv4 := none
  requestList : Option Bytes := none
  message : Option Bytes := none
  maximum : Option UInt16 := none
  t1 : Option UInt32 := none
  t2 : Option UInt32 := none
  vendorClass : Option Bytes := none
  clientId : Option Bytes := none
  tftp : Option Bytes := none
  bootfile : Option Bytes := none

private def readOption (xs : List Fragment) (code : UInt8) (decode : Bytes → Option α) :=
  optionalValue decode (lookup code xs)

def Parameters.parse (xs : List Fragment) : Option Parameters := do
  let kind ← Kind.parse (← lookup OptionCode.messageType xs)
  guard (maskFirst xs)
  let subnet ← readOption xs OptionCode.subnetMask Codec.ip.exact?
  let routers ← readOption xs OptionCode.router addresses
  let dns ← readOption xs OptionCode.dnsServers addresses
  let host ← readOption xs OptionCode.hostName nonemptyBytes
  let domain ← readOption xs OptionCode.domainName nonemptyBytes
  let broadcast ← readOption xs OptionCode.broadcastAddress Codec.ip.exact?
  let ntp ← readOption xs OptionCode.ntpServers addresses
  let requested ← readOption xs OptionCode.requestedAddress Codec.ip.exact?
  let duration ← readOption xs OptionCode.leaseTime Codec.word32.exact?
  let server ← readOption xs OptionCode.serverId Codec.ip.exact?
  let requestList ← readOption xs OptionCode.requestList nonemptyBytes
  let message ← readOption xs OptionCode.message nonemptyBytes
  let maximum ← readOption xs OptionCode.maximumSize maxSize
  let t1 ← readOption xs OptionCode.renewalTime Codec.word32.exact?
  let t2 ← readOption xs OptionCode.rebindingTime Codec.word32.exact?
  let vendorClass ← readOption xs OptionCode.vendorClass nonemptyBytes
  let clientId ← readOption xs OptionCode.clientId clientIdBytes
  let tftp ← readOption xs OptionCode.tftpServerName nonemptyBytes
  let bootfile ← readOption xs OptionCode.bootfileName nonemptyBytes
  return {
    kind := kind, subnet, routers, dns, host, domain, broadcast, ntp, requested, duration,
    server, requestList, message, maximum, t1, t2, vendorClass, clientId, tftp, bootfile }

private def fromOptions (bs : Bytes) : Option Parameters := do
  Parameters.parse (← Field.parse bs).fragments

#guard (fromOptions [53, 1, 1, 6, 2, 192, 0, 12, 1, 97, 6, 2, 2, 3, 255]).any fun p =>
  p.kind == .discover && p.dns == some [⟨192, 0, 2, 3⟩] && p.host == some [97]
#guard (fromOptions [53, 1, 3, 57, 2, 2, 64, 255]).any (·.maximum == some 576)
#guard (fromOptions [53, 1, 3, 57, 2, 2, 63, 255]).isNone
#guard (fromOptions [53, 1, 2, 3, 4, 1, 2, 3, 4, 1, 4, 255, 0, 0, 0, 255]).isNone
#guard (fromOptions [53, 1, 5, 6, 5, 1, 2, 3, 4, 5, 255]).isNone
#guard (fromOptions [53, 1, 5, 6, 0, 255]).isNone
#guard (fromOptions [53, 1, 1, 61, 1, 1, 255]).isNone
#guard (fromOptions [53, 1, 1, 55, 0, 255]).isNone
#guard (fromOptions [53, 1, 1, 53, 1, 1, 255]).isNone
#guard (fromOptions [53, 1, 9, 255]).isNone
#guard (fromOptions [255]).isNone

end Lutils.Dhcp
