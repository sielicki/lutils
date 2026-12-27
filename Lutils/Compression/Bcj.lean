-- SPDX-License-Identifier: Apache-2.0
/- XZ branch, call and jump filters (XZ File Format §5.3.2).
   Addresses wrap at 32 bits. Each scan leaves its incomplete tail alone. -/

namespace Lutils.Compression
namespace Bcj

private abbrev Buffer (n : Nat) := { bytes : ByteArray // bytes.size = n }

@[inline] private def byte {n : Nat} (buf : Buffer n) (i : Nat) (h : i < n) : UInt8 :=
  buf.val[i]'(by rw [buf.property]; exact h)

private theorem size_set (b : ByteArray) (i : Nat) (v : UInt8) (h : i < b.size) :
    (b.set i v h).size = b.size := by
  cases b
  exact Array.size_set h

@[inline] private def put {n : Nat} (buf : Buffer n) (i : Nat) (v : UInt8) (h : i < n) :
    Buffer n :=
  have fits : i < buf.val.size := by rw [buf.property]; exact h
  ⟨buf.val.set i v fits, (size_set buf.val i v fits).trans buf.property⟩

@[inline] private def word {n : Nat} (buf : Buffer n) (i : Nat) (h : i + 4 ≤ n) : UInt32 :=
  (byte buf i (by omega)).toUInt32 |||
    ((byte buf (i + 1) (by omega)).toUInt32 <<< 8) |||
    ((byte buf (i + 2) (by omega)).toUInt32 <<< 16) |||
    ((byte buf (i + 3) (by omega)).toUInt32 <<< 24)

@[inline] private def store {n : Nat} (buf : Buffer n) (i : Nat) (v : UInt32) (h : i + 4 ≤ n) :
    Buffer n :=
  let buf := put buf i v.toUInt8 (by omega)
  let buf := put buf (i + 1) (v >>> 8).toUInt8 (by omega)
  let buf := put buf (i + 2) (v >>> 16).toUInt8 (by omega)
  put buf (i + 3) (v >>> 24).toUInt8 (by omega)

@[inline] private def masked (w mask : UInt32) : UInt32 := w &&& mask

@[inline] private def swapBytes (w : UInt32) : UInt32 :=
  (w >>> 24) ||| masked (w >>> 8) 0xff00 ||| (masked w 0xff00 <<< 8) ||| (w <<< 24)

/-- The four fixed-width filters inspect one aligned word at a time. -/
@[inline] private def aligned {n : Nat} (decode : UInt32 → UInt32 → UInt32)
    (base : UInt32) (input : Buffer n) : Buffer n := Id.run do
  let mut buf := input
  for i in [0:n:4] do
    if h : i + 4 ≤ n then
      let w := word buf i h
      let result := decode (base + i.toUInt32) w
      if result != w then buf := store buf i result h
  return buf

private def powerPC (pc w : UInt32) : UInt32 :=
  let inst := swapBytes w
  if inst &&& 0xfc000003 == 0x48000001 then
    swapBytes (masked (inst - pc) 0x03fffffc ||| 0x48000001)
  else w

private def sparc (pc w : UInt32) : UInt32 :=
  let inst := swapBytes w
  if inst >>> 22 == 0x100 || inst >>> 22 == 0x1ff then
    let disp := inst - (pc >>> 2)
    let high : UInt32 := if disp &&& 0x400000 == 0 then 0x40000000 else 0x7fc00000
    swapBytes (high ||| masked disp 0x3fffff)
  else w

private def arm (pc w : UInt32) : UInt32 :=
  if w >>> 24 == 0xeb then
    masked (w - ((pc + 8) >>> 2)) 0xffffff ||| 0xeb000000
  else w

private def arm64 (pc w : UInt32) : UInt32 := Id.run do
  if w >>> 26 == 0x25 then return masked (w - (pc >>> 2)) 0x03ffffff ||| 0x94000000
  -- ADRP stores the low two page bits separately. Only signed 18-bit
  -- page numbers are filtered, so restore their sign in the 21-bit field.
  if w &&& 0x9f000000 != 0x90000000 then return w
  let page := masked (w >>> 29) 3 ||| masked (w >>> 3) 0x1ffffc
  if page >= 0x20000 && page < 0x1e0000 then return w
  let rel := masked (page - (pc >>> 12)) 0x3ffff
  let extended := if rel < 0x20000 then rel else rel ||| 0x1c0000
  return masked w 0x9f00001f ||| (masked extended 3 <<< 29) ||| ((extended >>> 2) <<< 5)

/-- Thumb BL splits the address across two consecutive halfwords. -/
private def thumb {n : Nat} (base : UInt32) (input : Buffer n) : Buffer n := Id.run do
  let mut buf := input
  let mut next := 0
  for i in [0:n:2] do
    if i < next then continue
    if h : i + 4 ≤ n then
      let w := word buf i h
      if w &&& 0xf800f800 == 0xf800f000 then
        let addr := (masked w 0x7ff <<< 11) ||| masked (w >>> 16) 0x7ff
        let rel := addr - ((base + i.toUInt32 + 4) >>> 1)
        let bits := masked (rel >>> 11) 0x7ff ||| (masked rel 0x7ff <<< 16)
        buf := store buf i (bits ||| 0xf800f000) h
        next := i + 4
  return buf

/-- In an Itanium bundle the template selects a suffix of the three 41-bit
slots as branches. Each slot's address fits in four bytes starting at 2, 7
or 12, with the low bit shifted by 2, 3 or 4 respectively. -/
private def ia64 {n : Nat} (base : UInt32) (input : Buffer n) : Buffer n := Id.run do
  let mut buf := input
  for i in [0:n:16] do
    if h : i + 16 ≤ n then
      let first := match (byte buf i (by omega)) &&& 0x1e with
        | 0x16 => 0 -- BBB
        | 0x12 => 1 -- MBB
        | 0x10 | 0x18 | 0x1c => 2 -- MIB, MMB, MFB
        | _ => 3
      for hk : k in [first:3] do
        have bound : k < 3 := hk.upper
        let j := i + 2 + 5 * k
        have fits : j + 4 ≤ n := by omega
        let w := word buf j fits
        let shift := k.toUInt32 + 2
        let field := w >>> shift
        let low := (w <<< 8) ||| (byte buf (j - 1) (by omega)).toUInt32
        if (field >>> 24) &&& 15 != 5 || (low >>> (shift + 4)) &&& 7 != 0 then continue
        let addr := masked field 0xfffff ||| masked (field >>> 3) 0x100000
        let rel := addr - ((base + i.toUInt32) >>> 4)
        let bits := masked rel 0xfffff ||| (masked rel 0x100000 <<< 3)
        let keep := masked w (~~~((0x8fffff : UInt32) <<< shift))
        buf := store buf j (keep ||| (bits <<< shift)) fits
  return buf

private def signByte (b : UInt8) : Bool := b == 0 || b == 255

/-- A skipped x86 opcode can overlap a later operand. A single overlap
forbids producing a sign byte at the old operand's end. Complementing the
overlapping bits and subtracting again restores the escaped displacement. -/
private def x86Operand (pc addr : UInt32) (history : Nat) : Option UInt32 := do
  guard (signByte (addr >>> 24).toUInt8)
  let mut rel := addr - pc
  if history != 0 then
    let shift : UInt32 ← match history with
      | 1 => some 16
      | 2 => some 8
      | 4 => some 0
      | _ => none
    guard (!signByte (addr >>> shift).toUInt8)
    if signByte (rel >>> shift).toUInt8 then
      let mask : UInt32 := (1 <<< (shift + 8)) - 1
      rel := (rel ^^^ mask) - pc
  let high : UInt32 := if rel &&& 0x1000000 == 0 then 0 else 0xff000000
  return high ||| masked rel 0xffffff

private def x86 {n : Nat} (base : UInt32) (input : Buffer n) : Buffer n := Id.run do
  let mut buf := input
  let mut next := 0
  let mut history := 0
  for i in [:n] do
    if i < next then continue
    if h : i + 5 ≤ n then
      let op := byte buf i (by omega)
      if op == 0xe8 || op == 0xe9 then
        let addr := word buf (i + 1) (by omega)
        if let some rel := x86Operand (base + i.toUInt32 + 5) addr history then
          buf := store buf (i + 1) rel (by omega)
          next := i + 5
          history := 0
        else history := (2 * history + 1) % 8
      else history := (2 * history) % 8
  return buf

/-- Convert the big-endian absolute halfword index into the J-type
immediate, whose fields are ordered 20, 10:1, 11, 19:12. -/
private def jal (pc w : UInt32) : UInt32 :=
  let addr := (masked w 0xf000 <<< 5) ||| (masked (w >>> 16) 255 <<< 9) ||| ((w >>> 24) <<< 1)
  let rel := addr - pc
  masked w 0xfff ||| (masked rel 0x100000 <<< 11) ||| (masked rel 0x7fe <<< 20) |||
    (masked rel 0x800 <<< 9) ||| masked rel 0xff000

private def pairedReg (r : UInt32) : Bool := r != 0 && r != 2

/-- An encoded AUIPC uses x2 and packs the next instruction into its top
20 bits. Ordinary pairs on the wire escape coincidental matches in the
original bytes. Their address is a literal with no PC or sign adjustment. -/
private def riscv {n : Nat} (base : UInt32) (input : Buffer n) : Buffer n := Id.run do
  let mut buf := input
  let mut next := 0
  for i in [0:n:2] do
    if i < next then continue
    -- Even JAL conversion requires a complete eight-byte window.
    if h : i + 8 ≤ n then
      let w := word buf i (by omega)
      let pc := base + i.toUInt32
      let rd := (w >>> 7) &&& 31
      if w &&& 127 == 0x6f && (rd == 1 || rd == 5) then
        buf := store buf i (jal pc w) (by omega)
        next := i + 4
      else if w &&& 127 == 0x17 then
        let second := word buf (i + 4) (by omega)
        if pairedReg rd then
          next := i + 6
          if second &&& 3 != 3 || (second >>> 15) &&& 31 != rd then continue
          let literal := masked w 0xfffff000 ||| (second >>> 20)
          buf := store buf i ((second <<< 12) ||| (0x117 : UInt32)) (by omega)
          buf := store buf (i + 4) literal (by omega)
        else
          next := i + 4
          let rs := w >>> 27
          if rd != 2 || (w >>> 12) &&& 3 != 3 || !pairedReg rs then continue
          let rel := swapBytes second - pc
          -- The 12-bit immediate in the second instruction is signed.
          let upper := (rel + 0x800) &&& 0xfffff000
          buf := store buf i (upper ||| (rs <<< 7) ||| 0x17) (by omega)
          buf := store buf (i + 4) ((rel <<< 20) ||| (w >>> 12)) (by omega)
        next := i + 8
  return buf

private def decode (filterId : Nat) (base : UInt32) {n : Nat} (buf : Buffer n) :
    Except String (Buffer n) :=
  match filterId with
  | 4 => .ok (x86 base buf)
  | 5 => .ok (aligned powerPC base buf)
  | 6 => .ok (ia64 base buf)
  | 7 => .ok (aligned arm base buf)
  | 8 => .ok (thumb base buf)
  | 9 => .ok (aligned sparc base buf)
  | 10 => .ok (aligned arm64 base buf)
  | 11 => .ok (riscv base buf)
  | _ => .error "unknown BCJ filter"

end Bcj

/-- Undo one BCJ filter after XZ has checked the start offset's alignment. -/
def bcjDecode (filterId startOffset : Nat) (input : ByteArray) : Except String ByteArray :=
  (Bcj.decode filterId startOffset.toUInt32 (n := input.size) ⟨input, rfl⟩).map Subtype.val

/-- BCJ changes operands in place without changing the block's decoded size. -/
theorem bcjDecode_size {filterId startOffset : Nat} {input output : ByteArray}
    (h : bcjDecode filterId startOffset input = .ok output) : output.size = input.size := by
  unfold bcjDecode at h
  generalize Bcj.decode filterId startOffset.toUInt32 (n := input.size) ⟨input, rfl⟩ = result at h
  cases result with
  | error _ => cases h
  | ok buf => cases h; exact buf.property

private def decodes (id base : Nat) (input output : Array UInt8) : Bool :=
  (bcjDecode id base ⟨input⟩).toOption == some ⟨output⟩

#guard (bcjDecode 3 0 ByteArray.empty).toOption.isNone
#guard decodes 4 0 #[0xe8, 0, 0, 0, 0] #[0xe8, 0xfb, 255, 255, 255]
#guard decodes 4 0xfffffffc #[0x90, 0xe9, 2, 0, 0, 0] #[0x90, 0xe9, 0, 0, 0, 0]
#guard decodes 4 0 #[0xe8, 0xe8, 0, 0, 1, 0] #[0xe8, 0xe8, 255, 255, 0xfe, 0]
#guard decodes 5 4 #[0x48, 0, 0, 5] #[0x48, 0, 0, 1]
#guard decodes 6 16 #[22, 0, 4, 0, 0, 20, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
  #[22, 0, 0, 0, 0, 20, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
#guard decodes 7 0 #[2, 0, 0, 0xeb, 9] #[0, 0, 0, 0xeb, 9]
#guard decodes 8 0 #[0, 0xf0, 2, 0xf8] #[0, 0xf0, 0, 0xf8]
#guard decodes 9 4 #[0x40, 0, 0, 0] #[0x7f, 255, 255, 255]
#guard decodes 10 4 #[1, 0, 0, 0x94] #[0, 0, 0, 0x94]
#guard decodes 10 4096 #[0, 0, 0, 0x90] #[0xe0, 255, 255, 0xf0]
#guard decodes 11 2 #[0xef, 0, 0, 2] #[0xef, 0, 0, 2]
#guard decodes 11 2 #[0xef, 0, 0, 2, 0, 0, 0, 0] #[0xef, 0, 0x20, 0, 0, 0, 0, 0]
#guard decodes 11 4 #[0x17, 0x71, 14, 8, 0, 0, 0, 0] #[0x97, 0, 0, 0, 0xe7, 0x80, 0xc0, 0xff]
#guard decodes 11 4 #[0x97, 0, 0, 0, 0xe7, 0x80, 0, 0] #[0x17, 0x71, 14, 8, 0, 0, 0, 0]

end Lutils.Compression
