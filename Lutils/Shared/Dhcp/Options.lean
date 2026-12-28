-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Dhcp.Packet

namespace Lutils.Dhcp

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
  | .offer | .ack | .nak => 2
  | _ => 1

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

def maxSize (bs : Bytes) : Option UInt16 :=
  match Codec.word16.exact? bs with
  | none => none
  | some n => if 576 ≤ n.toNat then some n else none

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
    simp [maxSize, eq, valid]

/-- RFC 2132 §3.3 requires the subnet mask before any router addresses. -/
def maskFirst (xs : List Fragment) : Bool :=
  !(xs.any (·.code == 1)) ||
    xs.findIdx (·.code == 1) ≤ xs.findIdx (·.code == 3)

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

def Parameters.parse (xs : List Fragment) : Option Parameters := do
  let kind ← Kind.parse (← lookup 53 xs)
  guard (maskFirst xs)
  let subnet ← optionalValue Codec.ip.exact? (lookup 1 xs)
  let routers ← optionalValue addresses (lookup 3 xs)
  let dns ← optionalValue addresses (lookup 6 xs)
  let host ← optionalValue (atLeast 1) (lookup 12 xs)
  let domain ← optionalValue (atLeast 1) (lookup 15 xs)
  let broadcast ← optionalValue Codec.ip.exact? (lookup 28 xs)
  let ntp ← optionalValue addresses (lookup 42 xs)
  let requested ← optionalValue Codec.ip.exact? (lookup 50 xs)
  let duration ← optionalValue Codec.word32.exact? (lookup 51 xs)
  let server ← optionalValue Codec.ip.exact? (lookup 54 xs)
  let requestList ← optionalValue (atLeast 1) (lookup 55 xs)
  let message ← optionalValue (atLeast 1) (lookup 56 xs)
  let maximum ← optionalValue maxSize (lookup 57 xs)
  let t1 ← optionalValue Codec.word32.exact? (lookup 58 xs)
  let t2 ← optionalValue Codec.word32.exact? (lookup 59 xs)
  let vendorClass ← optionalValue (atLeast 1) (lookup 60 xs)
  let clientId ← optionalValue (atLeast 2) (lookup 61 xs)
  let tftp ← optionalValue (atLeast 1) (lookup 66 xs)
  let bootfile ← optionalValue (atLeast 1) (lookup 67 xs)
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
