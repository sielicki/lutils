-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Dhcp.Wire

namespace Lutils.Dhcp

-- PAD and END each occupy one octet with no following length byte.
abbrev OptionCode.pad : UInt8 := 0
abbrev OptionCode.endMarker : UInt8 := 255

private def paddingBytes (n : Nat) : Bytes := List.replicate n OptionCode.pad

/-- One physical TLV. An unknown code (including one with a zero-length
payload) requires no special case. Its length must fit in one octet. -/
structure Fragment where
  code : UInt8
  value : Bytes
  nonpad : code ≠ OptionCode.pad
  nonend : code ≠ OptionCode.endMarker
  fits : value.length < UInt8.size
  deriving DecidableEq

inductive Item where
  | pad
  | tlv (f : Fragment)
  deriving DecidableEq

def Item.encode : Item → Bytes
  | .pad => [OptionCode.pad]
  | .tlv f => f.code :: UInt8.ofNat f.value.length :: f.value

theorem Item.positive (i : Item) : 0 < i.encode.length := by
  cases i <;> simp [Item.encode]

/-- One decoding step includes its exact unconsumed suffix. END is
recognized only in the code position, never inside a payload. -/
inductive Step where
  | more (item : Item) (rest : Bytes)
  | done (padding : Nat)

namespace Step

def encode : Step → Bytes
  | .more i rest => i.encode ++ rest
  | .done n => OptionCode.endMarker :: paddingBytes n

def parse : Bytes → Option Step
  | [] => none
  | code :: tail =>
    if hp : code = OptionCode.pad then some (.more .pad tail)
    else if he : code = OptionCode.endMarker then
      if tail = paddingBytes tail.length then some (.done tail.length) else none
    else match tail with
      | [] => none
      | n :: bs =>
        -- Only traverse the payload. Repeatedly measuring the whole suffix
        -- would make decoding a long sequence of short TLVs quadratic.
        if h : (bs.take n.toNat).length = n.toNat then
          let f : Fragment := ⟨code, bs.take n.toNat, hp, he, by rw [h]; exact n.toNat_lt⟩
          some (.more (.tlv f) (bs.drop n.toNat))
        else none

theorem roundtrip (s : Step) : parse s.encode = some s := by
  cases s with
  | done n => simp [encode, parse, paddingBytes, OptionCode.pad, OptionCode.endMarker]
  | more i rest =>
    cases i with
    | pad => rfl
    | tlv f =>
      have hn : (UInt8.ofNat f.value.length).toNat = f.value.length :=
        Nat.mod_eq_of_lt f.fits
      simp [encode, Item.encode, parse, f.nonpad, f.nonend, hn]

theorem lossless (bs : Bytes) (s : Step) (ok : parse bs = some s) : s.encode = bs := by
  cases bs with
  | nil => contradiction
  | cons code tail =>
    simp only [parse] at ok
    split at ok
    · rename_i hp
      subst code
      cases ok
      rfl
    · split at ok
      · rename_i he
        subst code
        split at ok
        · rename_i hz
          cases ok
          exact congrArg (List.cons OptionCode.endMarker) hz.symm
        · contradiction
      · cases tail with
        | nil => contradiction
        | cons n vs =>
          by_cases h : (vs.take n.toNat).length = n.toNat
          · simp only [dite_eq_left h] at ok
            cases ok
            have hn : UInt8.ofNat n.toNat = n :=
              UInt8.toNat_inj.mp (Nat.mod_eq_of_lt n.toNat_lt)
            simp only [encode, Item.encode, List.cons_append, h, hn, List.take_append_drop]
          · simp only [dite_eq_right h] at ok
            contradiction

theorem truncated (code n : UInt8) (bs : Bytes)
    (hp : code ≠ OptionCode.pad) (he : code ≠ OptionCode.endMarker)
    (short : bs.length < n.toNat) : parse (code :: n :: bs) = none := by
  have h : (bs.take n.toNat).length ≠ n.toNat := by
    rw [List.length_take]
    omega
  simp only [parse, dite_eq_right hp, dite_eq_right he, dite_eq_right h]

end Step

/-- A complete, individually terminated options field. Keep PAD positions
and the exact number of trailing zeros for byte-for-byte forwarding. -/
structure Field where
  items : List Item
  padding : Nat := 0
  deriving DecidableEq

namespace Field

def body (items : List Item) : Bytes := items.flatMap Item.encode

def encode (f : Field) : Bytes := body f.items ++ (Step.done f.padding).encode

def fragments (f : Field) : List Fragment :=
  f.items.filterMap fun
    | .pad => none
    | .tlv v => some v

/-- Every successful step consumes at least one octet. Using one unit of
fuel per step lets the executable scan tail-recursively, including runs of PAD. -/
def scan : Nat → Bytes → List Item → Option Field
  | 0, _, _ => none
  | fuel + 1, bs, acc =>
    match Step.parse bs with
    | none => none
    | some (.done n) => some ⟨acc.reverse, n⟩
    | some (.more i rest) => scan fuel rest (i :: acc)

def parse (bs : Bytes) : Option Field := scan bs.length bs []

theorem body_bound (items : List Item) : items.length ≤ (body items).length := by
  induction items with
  | nil => exact Nat.le_refl _
  | cons i is ih =>
    have hs := i.positive
    change (i :: is).length ≤ (i.encode ++ body is).length
    rw [List.length_cons, List.length_append]
    omega

/-- The field ends with one END octet followed by the recorded padding. -/
theorem size (f : Field) : f.encode.length = (body f.items).length + (f.padding + 1) := by
  simp [encode, Step.encode, paddingBytes]

theorem scan_encode (items acc : List Item) (n fuel : Nat) (enough : items.length < fuel) :
    scan fuel (encode ⟨items, n⟩) acc = some ⟨acc.reverse ++ items, n⟩ := by
  induction items generalizing acc fuel with
  | nil =>
    cases fuel with
    | zero => omega
    | succ fuel =>
      change scan (fuel + 1) (Step.encode (.done n)) _ = _
      rw [scan, Step.roundtrip]
      simp
  | cons i is ih =>
    cases fuel with
    | zero => omega
    | succ fuel =>
      change scan (fuel + 1) ((i.encode ++ body is) ++ (Step.done n).encode) _ = _
      rw [List.append_assoc]
      change scan (fuel + 1) (Step.encode (.more i (encode ⟨is, n⟩))) _ = _
      rw [scan, Step.roundtrip]
      simpa [List.append_assoc] using ih (i :: acc) fuel (Nat.lt_of_succ_lt_succ enough)

theorem roundtrip (f : Field) : parse f.encode = some f := by
  have hb := body_bound f.items
  have hs := f.size
  exact scan_encode f.items [] f.padding f.encode.length (by omega)

theorem scan_lossless (fuel : Nat) (bs : Bytes) (acc : List Item) (f : Field)
    (ok : scan fuel bs acc = some f) : f.encode = body acc.reverse ++ bs := by
  induction fuel generalizing bs acc with
  | zero => contradiction
  | succ fuel ih =>
    rw [scan] at ok
    split at ok
    · contradiction
    · rename_i n h
      cases ok
      rw [← Step.lossless bs (.done n) h]
      rfl
    · rename_i i rest h
      rw [ih rest (i :: acc) ok, ← Step.lossless bs (.more i rest) h]
      simp [body, Step.encode, List.append_assoc]

theorem parse_iff (bs : Bytes) (f : Field) : parse bs = some f ↔ bs = f.encode := by
  constructor
  · intro ok
    exact (scan_lossless bs.length bs [] f ok).symm
  · rintro rfl
    exact f.roundtrip

theorem terminated (bs : Bytes) (f : Field) (ok : parse bs = some f) :
    bs = body f.items ++ OptionCode.endMarker :: List.replicate f.padding OptionCode.pad :=
  (parse_iff bs f).mp ok

#guard parse [255] = some ⟨[], 0⟩
#guard parse [0, 200, 3, 255, 0, 1, 0, 201, 0, 255, 0, 0] =
  some ⟨[.pad, .tlv ⟨200, [255, 0, 1], by decide, by decide, by decide⟩,
         .pad, .tlv ⟨201, [], by decide, by decide, by decide⟩], 2⟩
#guard (parse []).isNone
#guard (parse [0, 0, 0]).isNone
#guard (parse [255, 0, 1]).isNone
#guard (parse [123]).isNone
#guard (parse [123, 3, 1, 255]).isNone
#guard (parse [123, 1, 255]).isNone
#guard (parse ([199, 255] ++ List.replicate 255 0 ++ [255])).isSome

end Field
end Lutils.Dhcp
