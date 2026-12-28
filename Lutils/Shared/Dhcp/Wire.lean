-- SPDX-License-Identifier: Apache-2.0
namespace Lutils.Dhcp

abbrev Bytes := List UInt8

-- RFC 2131 §2, Table 1. The capacities are in octets, including any
-- terminator and padding. Option overload leaves these widths unchanged.
def hardwareCapacity : Nat := 16
def serverNameCapacity : Nat := 64
def bootFileCapacity : Nat := 128

/-- BROADCAST occupies the high bit of the BOOTP flags word. -/
def broadcastFlag : UInt16 := 0x8000

/-- A fixed width field preserves even the bytes past the first NUL. Both
BOOTP text fields can instead be binary DHCP option streams. -/
structure Fixed (n : Nat) where
  bytes : Bytes
  size : bytes.length = n
  deriving DecidableEq

def Fixed.zeros (n : Nat) : Fixed n :=
  ⟨List.replicate n 0, by simp⟩

/-- Fixed-width network codec. The suffix laws let a caller compose fields
without trusting an offset or accidentally consuming the next field. -/
structure Codec (α : Type) where
  width : Nat
  put : α → Bytes
  read : Bytes → Option (α × Bytes)
  size : ∀ x, (put x).length = width
  read_put : ∀ x rest, read (put x ++ rest) = some (x, rest)
  put_read : ∀ input x rest, read input = some (x, rest) → put x ++ rest = input

namespace Codec

def byte : Codec UInt8 where
  width := 1
  put b := [b]
  read
    | [] => none
    | b :: bs => some (b, bs)
  size _ := rfl
  read_put _ _ := rfl
  put_read input b rest h := by
    cases input with
    | nil => contradiction
    | cons c cs =>
      change some (c, cs) = some (b, rest) at h
      cases h
      rfl

def fixed (n : Nat) : Codec (Fixed n) where
  width := n
  put x := x.bytes
  read input :=
    if h : n ≤ input.length then
      some (⟨input.take n, by simp [Nat.min_eq_left h]⟩, input.drop n)
    else none
  size x := x.size
  read_put x rest := by
    rcases x with ⟨bs, rfl⟩
    simp
  put_read input x rest h := by
    split at h
    · cases h
      exact List.take_append_drop _ _
    · contradiction

def pair (a : Codec α) (b : Codec β) : Codec (α × β) where
  width := a.width + b.width
  put x := a.put x.1 ++ b.put x.2
  read input :=
    match a.read input with
    | none => none
    | some (x, mid) =>
      match b.read mid with
      | none => none
      | some (y, rest) => some ((x, y), rest)
  size x := by simp [a.size, b.size]
  read_put x rest := by simp [List.append_assoc, a.read_put, b.read_put]
  put_read input x rest h := by
    split at h
    · contradiction
    · rename_i v mid hv
      split at h
      · contradiction
      · rename_i w tail hw
        simp only [Option.some.injEq, Prod.mk.injEq] at h
        obtain ⟨hx, hr⟩ := h
        subst x rest
        exact (List.append_assoc _ _ _).trans
          ((congrArg (a.put v ++ ·) (b.put_read mid w tail hw)).trans
            (a.put_read input v mid hv))

def iso (c : Codec α) (f : α → β) (g : β → α)
    (fg : ∀ y, f (g y) = y) (gf : ∀ x, g (f x) = x) : Codec β where
  width := c.width
  put y := c.put (g y)
  read input :=
    match c.read input with
    | none => none
    | some (x, rest) => some (f x, rest)
  size y := c.size _
  read_put y rest := by simp [c.read_put, fg]
  put_read input y rest h := by
    split at h
    · contradiction
    · rename_i x tail hx
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨hy, hr⟩ := h
      subst y rest
      simpa only [gf] using c.put_read input x tail hx

/-- Parse exactly one value. Reject both truncated data and unconsumed bytes. -/
def exact? (c : Codec α) (bs : Bytes) : Option α :=
  match c.read bs with
  | some (x, []) => some x
  | _ => none

theorem exact_iff (c : Codec α) (bs : Bytes) (x : α) :
    c.exact? bs = some x ↔ bs = c.put x := by
  constructor
  · intro h
    unfold exact? at h
    split at h
    · rename_i y hy
      have := Option.some.inj h
      subst x
      simpa using (c.put_read bs y [] hy).symm
    · contradiction
  · rintro rfl
    have h := c.read_put x []
    simp only [List.append_nil] at h
    simp [exact?, h]

theorem narrow8 (n : Nat) : (UInt8.ofNat n).toNat = n % UInt8.size := rfl
theorem narrow16 (n : Nat) : (UInt16.ofNat n).toNat = n % UInt16.size := rfl
theorem narrow32 (n : Nat) : (UInt32.ofNat n).toNat = n % UInt32.size := rfl

-- In network order the first half is the high half. Narrowing extracts
-- the low half and division by the low half's radix extracts the high half.
private def joinOctets (p : UInt8 × UInt8) : UInt16 :=
  UInt16.ofNat (UInt8.size * p.1.toNat + p.2.toNat)

private def splitOctets (x : UInt16) : UInt8 × UInt8 :=
  (UInt8.ofNat (x.toNat / UInt8.size), UInt8.ofNat x.toNat)

def word16 : Codec UInt16 :=
  (byte.pair byte).iso joinOctets splitOctets
    (by
      intro x
      have := x.toNat_lt
      simp only [joinOctets, splitOctets, ← UInt16.toNat_inj, narrow16, narrow8,
        UInt8.size, UInt16.size]
      omega)
    (by
      rintro ⟨a, b⟩
      have ha := a.toNat_lt
      have hb := b.toNat_lt
      simp only [joinOctets, splitOctets, Prod.mk.injEq, ← UInt8.toNat_inj,
        narrow8, narrow16, UInt8.size, UInt16.size]
      omega)

private def joinWords (p : UInt16 × UInt16) : UInt32 :=
  UInt32.ofNat (UInt16.size * p.1.toNat + p.2.toNat)

private def splitWords (x : UInt32) : UInt16 × UInt16 :=
  (UInt16.ofNat (x.toNat / UInt16.size), UInt16.ofNat x.toNat)

def word32 : Codec UInt32 :=
  (word16.pair word16).iso joinWords splitWords
    (by
      intro x
      have := x.toNat_lt
      simp only [joinWords, splitWords, ← UInt32.toNat_inj, narrow32, narrow16,
        UInt16.size, UInt32.size]
      omega)
    (by
      rintro ⟨a, b⟩
      have ha := a.toNat_lt
      have hb := b.toNat_lt
      simp only [joinWords, splitWords, Prod.mk.injEq, ← UInt16.toNat_inj,
        narrow16, narrow32, UInt16.size, UInt32.size]
      omega)

end Codec

structure IPv4 where
  a : UInt8
  b : UInt8
  c : UInt8
  d : UInt8
  deriving DecidableEq, BEq

def IPv4.zero : IPv4 := ⟨0, 0, 0, 0⟩
def IPv4.broadcast : IPv4 := ⟨255, 255, 255, 255⟩

open Codec in
def Codec.ip : Codec IPv4 :=
  (byte.pair (byte.pair (byte.pair byte))).iso
    (fun (a, b, c, d) => ⟨a, b, c, d⟩) (fun x => (x.a, x.b, x.c, x.d))
    (fun _ => rfl) (fun _ => rfl)

/-- RFC 2131 §2, Figure 1. The cookie and options follow this fixed header. -/
def headerBytes : Nat :=
  let control := 4 * Codec.byte.width  -- op, htype, hlen, hops
  let transaction := Codec.word32.width + 2 * Codec.word16.width  -- xid, secs, flags
  let addresses := 4 * Codec.ip.width  -- ciaddr, yiaddr, siaddr, giaddr
  control + transaction + addresses + hardwareCapacity + serverNameCapacity + bootFileCapacity

/-- RFC 2131 §2, including all fixed BOOTP fields. This layer is lossless.
Direction, hlen and DHCP-specific constraints are checked separately. -/
structure Header where
  op : UInt8
  htype : UInt8
  hlen : UInt8
  hops : UInt8 := 0
  xid : UInt32
  secs : UInt16 := 0
  flags : UInt16 := 0
  ciaddr : IPv4 := .zero
  yiaddr : IPv4 := .zero
  siaddr : IPv4 := .zero
  giaddr : IPv4 := .zero
  chaddr : Fixed hardwareCapacity := .zeros hardwareCapacity
  sname : Fixed serverNameCapacity := .zeros serverNameCapacity
  file : Fixed bootFileCapacity := .zeros bootFileCapacity
  deriving DecidableEq

def Header.broadcast (h : Header) : Bool := h.flags >= broadcastFlag
def Header.hardware (h : Header) : Bytes := h.chaddr.bytes.take h.hlen.toNat

open Codec in
def Header.codec : Codec Header :=
  (pair byte <| pair byte <| pair byte <| pair byte <| pair word32 <|
   pair word16 <| pair word16 <| pair ip <| pair ip <| pair ip <| pair ip <|
   pair (fixed hardwareCapacity) <| pair (fixed serverNameCapacity) (fixed bootFileCapacity)).iso
    (fun (op, ht, hl, hops, xid, secs, flags, ci, yi, si, gi, ch, sn, file) =>
      ⟨op, ht, hl, hops, xid, secs, flags, ci, yi, si, gi, ch, sn, file⟩)
    (fun h => (h.op, h.htype, h.hlen, h.hops, h.xid, h.secs, h.flags,
      h.ciaddr, h.yiaddr, h.siaddr, h.giaddr, h.chaddr, h.sname, h.file))
    (fun _ => rfl) (fun _ => rfl)

theorem Header.size (h : Header) : (Header.codec.put h).length = headerBytes := Header.codec.size h

theorem Header.roundtrip (h : Header) (tail : Bytes) :
    Header.codec.read (Header.codec.put h ++ tail) = some (h, tail) := Header.codec.read_put _ _

theorem Header.consumed (input tail : Bytes) (h : Header)
    (ok : Header.codec.read input = some (h, tail)) : input.length = headerBytes + tail.length := by
  rw [← Header.codec.put_read input h tail ok, List.length_append, h.size]

theorem Header.hardware_length (h : Header) (fits : h.hlen.toNat ≤ hardwareCapacity) :
    h.hardware.length = h.hlen.toNat := by
  simp [Header.hardware, h.chaddr.size, Nat.min_eq_left fits]

#guard Codec.word16.put 0xabcd == [0xab, 0xcd]
#guard Codec.word32.exact? [0xfe, 0xdc, 0xba, 0x98] == some 0xfedcba98
#guard (Codec.word32.exact? [0, 0, 0]).isNone
#guard (Codec.word32.exact? [0, 0, 0, 0, 0]).isNone
#guard headerBytes == 236
#guard (Header.codec.read (List.replicate 235 0)).isNone
#guard !(Header.broadcast { op := 1, htype := 1, hlen := 6, xid := 0, flags := 0x7fff })
#guard Header.broadcast { op := 1, htype := 1, hlen := 6, xid := 0, flags := 0x8000 }

end Lutils.Dhcp
