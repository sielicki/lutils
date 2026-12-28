-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Dhcp.Field

namespace Lutils.Dhcp

/-- Preserve the raw header, including any overloaded fields. Parse those
fields separately so a malformed TLV cannot borrow bytes from another field. -/
structure Packet where
  header : Header
  options : Field
  deriving DecidableEq

namespace Packet

def cookie : UInt32 := 0x63825363
def leading : Codec (Header × UInt32) := Header.codec.pair Codec.word32

def encode (p : Packet) : Bytes :=
  leading.put (p.header, cookie) ++ p.options.encode

def parse (bs : Bytes) : Option Packet :=
  match leading.read bs with
  | none => none
  | some ((h, magic), rest) =>
    if magic = cookie then
      match Field.parse rest with
      | none => none
      | some f => some ⟨h, f⟩
    else none

theorem roundtrip (p : Packet) : parse p.encode = some p := by
  simp [parse, encode, leading.read_put, Field.roundtrip]

theorem parse_iff (bs : Bytes) (p : Packet) : parse bs = some p ↔ bs = p.encode := by
  constructor
  · intro ok
    unfold parse at ok
    split at ok
    · contradiction
    · rename_i h magic rest head
      split at ok
      · rename_i valid
        subst magic
        split at ok
        · contradiction
        · rename_i f tail
          cases ok
          exact (leading.put_read bs (h, cookie) rest head).symm.trans
            (congrArg (leading.put (h, cookie) ++ ·) ((Field.parse_iff rest f).mp tail))
      · contradiction
  · rintro rfl
    exact p.roundtrip

theorem injective {p q : Packet} (same : p.encode = q.encode) : p = q := by
  have h := congrArg parse same
  rwa [roundtrip, roundtrip, Option.some.injEq] at h

theorem size (p : Packet) : p.encode.length = 240 + p.options.encode.length := by
  simp only [encode, List.length_append, leading.size]
  rfl

theorem minimum (bs : Bytes) (p : Packet) (ok : parse bs = some p) : 241 ≤ bs.length := by
  rw [(parse_iff bs p).mp ok, size, Field.size]
  omega

theorem wrong_cookie (h : Header) (magic : UInt32) (rest : Bytes) (bad : magic ≠ cookie) :
    parse (leading.put (h, magic) ++ rest) = none := by
  simp [parse, leading.read_put, bad]

end Packet

/-- RFC 3396 concatenates repeated fragments in encounter order, even
where unrelated options intervene or a split occurs inside a word. -/
def payload (code : UInt8) (xs : List Fragment) : Bytes :=
  xs.flatMap fun f => if f.code = code then f.value else []

def lookup (code : UInt8) (xs : List Fragment) : Option Bytes :=
  if xs.any (·.code == code) then some (payload code xs) else none

theorem payload_append (c : UInt8) (xs ys : List Fragment) :
    payload c (xs ++ ys) = payload c xs ++ payload c ys := by
  simp [payload]

theorem payload_other (c : UInt8) (f : Fragment) (xs : List Fragment) (ne : f.code ≠ c) :
    payload c (f :: xs) = payload c xs := by
  simp [payload, ne]

/-- A TLV's one-octet length counts only the value. -/
private def fragmentCapacity : Nat := UInt8.size - 1

private theorem drop_fragment_lt (bs : Bytes) (large : ¬ bs.length < UInt8.size) :
    (bs.drop fragmentCapacity).length < bs.length := by
  rw [List.length_drop]
  have positive : 0 < bs.length :=
    Nat.lt_of_lt_of_le (by decide : 0 < UInt8.size) (Nat.le_of_not_lt large)
  exact Nat.sub_lt positive (by decide)

/-- Emit one TLV even for an empty value. Split only when the length overflows. -/
def fragment (code : UInt8) (hp : code ≠ OptionCode.pad) (he : code ≠ OptionCode.endMarker)
    (bs : Bytes) : List Fragment :=
  if h : bs.length < UInt8.size then [⟨code, bs, hp, he, h⟩]
  else
    ⟨code, bs.take fragmentCapacity, hp, he, by
      rw [List.length_take]
      exact Nat.lt_of_le_of_lt (Nat.min_le_left _ _) (by decide : fragmentCapacity < UInt8.size)⟩ ::
      fragment code hp he (bs.drop fragmentCapacity)
termination_by bs.length
decreasing_by exact drop_fragment_lt bs h

theorem fragment_roundtrip (c : UInt8) (hp : c ≠ 0) (he : c ≠ 255) (bs : Bytes) :
    payload c (fragment c hp he bs) = bs := by
  rw [fragment]
  split
  · simp [payload]
  · have ih := fragment_roundtrip c hp he (bs.drop fragmentCapacity)
    simpa [payload] using congrArg (bs.take fragmentCapacity ++ ·) ih
termination_by bs.length
decreasing_by exact drop_fragment_lt bs (by assumption)

theorem lookup_fragment (c : UInt8) (hp : c ≠ 0) (he : c ≠ 255) (bs : Bytes) :
    lookup c (fragment c hp he bs) = some bs := by
  have seen : (fragment c hp he bs).any (·.code == c) = true := by
    rw [fragment]
    split <;> simp
  simp [lookup, seen, fragment_roundtrip]

abbrev OptionCode.overload : UInt8 := 52

inductive Overload where
  | neither | file | sname | both
  deriving DecidableEq, BEq

def Overload.parse : Option Bytes → Option Overload
  | none => some .neither
  | some [1] => some .file
  | some [2] => some .sname
  | some [3] => some .both
  | _ => none

/-- A secondary field must end locally, have only zero padding, and cannot
introduce another overload directive. Unselected bytes remain opaque. -/
def secondary (enabled : Bool) (bs : Bytes) : Option (List Fragment) := do
  if !enabled then return []
  let field ← Field.parse bs
  let xs := field.fragments
  guard (lookup OptionCode.overload xs).isNone
  return xs

structure Aggregate where
  main : List Fragment
  file : List Fragment
  sname : List Fragment
  deriving DecidableEq

def Aggregate.all (a : Aggregate) : List Fragment := a.main ++ a.file ++ a.sname

def Packet.aggregate (p : Packet) : Option Aggregate := do
  let main := p.options.fragments
  let mode ← Overload.parse (lookup OptionCode.overload main)
  let file ← secondary (mode == .file || mode == .both) p.header.file.bytes
  let sname ← secondary (mode == .sname || mode == .both) p.header.sname.bytes
  return ⟨main, file, sname⟩

theorem Aggregate.order (a : Aggregate) (c : UInt8) :
    payload c a.all = payload c a.main ++ payload c a.file ++ payload c a.sname := by
  rw [Aggregate.all, payload_append, payload_append]

theorem Packet.plain (p : Packet) (plain : lookup 52 p.options.fragments = none) :
    p.aggregate = some ⟨p.options.fragments, [], []⟩ := by
  simp only [Packet.aggregate, OptionCode.overload, plain]
  rfl

#guard Codec.word32.put Packet.cookie == [99, 130, 83, 99]
#guard (Packet.parse (List.replicate 236 0 ++ [99, 130, 83, 99])).isNone
#guard (Packet.parse (List.replicate 236 0 ++ [99, 130, 83, 98, 255])).isNone
#guard (fragment 200 (by decide) (by decide) []).map (·.value.length) == [0]
#guard (fragment 200 (by decide) (by decide) (List.replicate 255 1)).map
  (·.value.length) == [255]
#guard (fragment 200 (by decide) (by decide) (List.replicate 256 1)).map
  (·.value.length) == [255, 1]
#guard (fragment 200 (by decide) (by decide) (List.replicate 511 1)).map
  (·.value.length) == [255, 255, 1]
#guard (secondary true [52, 1, 3, 255]).isNone
#guard (secondary true [199, 3, 0, 255]).isNone
#guard secondary false [199, 3, 0, 255] = some []
#guard (Overload.parse (some [0])).isNone
#guard (Overload.parse (some [1, 2])).isNone

end Lutils.Dhcp
