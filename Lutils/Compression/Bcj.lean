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
  let secondByteMask : UInt32 := 0xff00
  (w >>> 24) ||| masked (w >>> 8) secondByteMask ||| (masked w secondByteMask <<< 8) ||| (w <<< 24)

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
  let branchLink : UInt32 := 0x48000001
  let dispMask : UInt32 := 0x03fffffc
  let inst := swapBytes w
  if inst &&& (~~~dispMask) == branchLink then
    swapBytes (masked (inst - pc) dispMask ||| branchLink)
  else w

private def sparc (pc w : UInt32) : UInt32 :=
  let positiveCall : UInt32 := 0x40000000
  let negativeCall : UInt32 := 0x7fc00000
  let dispMask : UInt32 := 0x3fffff
  let signBit : UInt32 := 0x400000
  let inst := swapBytes w
  let prefixBits := inst &&& (~~~dispMask)
  if prefixBits == positiveCall || prefixBits == negativeCall then
    let disp := inst - (pc >>> 2)
    let high := if disp &&& signBit == 0 then positiveCall else negativeCall
    swapBytes (high ||| masked disp dispMask)
  else w

private def arm (pc w : UInt32) : UInt32 :=
  let branchLink : UInt32 := 0xeb000000
  let dispMask : UInt32 := 0xffffff
  let pcBias : UInt32 := 8
  if w &&& (~~~dispMask) == branchLink then
    masked (w - ((pc + pcBias) >>> 2)) dispMask ||| branchLink
  else w

private def arm64 (pc w : UInt32) : UInt32 := Id.run do
  let branchLink : UInt32 := 0x94000000
  let dispMask : UInt32 := 0x03ffffff
  if w &&& (~~~dispMask) == branchLink then
    return masked (w - (pc >>> 2)) dispMask ||| branchLink
  -- ADRP stores the low two page bits separately. Only signed 18-bit
  -- page numbers are filtered, so restore their sign in the 21-bit field.
  let adrp : UInt32 := 0x90000000
  let opcodeMask : UInt32 := 0x9f000000
  if w &&& opcodeMask != adrp then return w
  let rdMask : UInt32 := 0x1f
  let pageLowMask : UInt32 := 0x3
  let pageHighMask : UInt32 := 0x1ffffc
  let signBit : UInt32 := 0x20000
  let relMask : UInt32 := 0x3ffff
  let extensionMask : UInt32 := 0x1c0000
  let page := masked (w >>> 29) pageLowMask ||| masked (w >>> 3) pageHighMask
  if page >= signBit && page < (extensionMask ||| signBit) then return w
  let rel := masked (page - (pc >>> 12)) relMask
  let extended := if rel < signBit then rel else rel ||| extensionMask
  return masked w (opcodeMask ||| rdMask) ||| (masked extended pageLowMask <<< 29) |||
    ((extended >>> 2) <<< 5)

/-- Thumb BL splits the address across two consecutive halfwords. -/
private def thumb {n : Nat} (base : UInt32) (input : Buffer n) : Buffer n := Id.run do
  let branchLink : UInt32 := 0xf800f000
  let opcodeMask : UInt32 := 0xf800f800
  let halfMask : UInt32 := 0x7ff
  let pcBias : UInt32 := 4
  let mut buf := input
  let mut next := 0
  for i in [0:n:2] do
    if i < next then continue
    if h : i + 4 ≤ n then
      let w := word buf i h
      if w &&& opcodeMask == branchLink then
        let addr := (masked w halfMask <<< 11) ||| masked (w >>> 16) halfMask
        let rel := addr - ((base + i.toUInt32 + pcBias) >>> 1)
        let bits := masked (rel >>> 11) halfMask ||| (masked rel halfMask <<< 16)
        buf := store buf i (bits ||| branchLink) h
        next := i + 4
  return buf

/-- In an Itanium bundle the template selects a suffix of the three 41-bit
slots as branches. Each slot's address fits in four bytes starting at 2, 7
or 12, with the low bit shifted by 2, 3 or 4 respectively. -/
private def ia64 {n : Nat} (base : UInt32) (input : Buffer n) : Buffer n := Id.run do
  let templateMask : UInt8 := 0x1e
  let opcodeMask : UInt32 := 0xf
  let branchOpcode : UInt32 := 5
  let zeroFieldMask : UInt32 := 0x7
  let dispMask : UInt32 := 0xfffff
  let signBit : UInt32 := 0x100000
  let encodedMask := dispMask ||| (signBit <<< 3)
  let mut buf := input
  for i in [0:n:16] do
    if h : i + 16 ≤ n then
      let first := match (byte buf i (by omega)) &&& templateMask with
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
        if (field >>> 24) &&& opcodeMask != branchOpcode ||
            (low >>> (shift + 4)) &&& zeroFieldMask != 0 then continue
        let addr := masked field dispMask ||| masked (field >>> 3) signBit
        let rel := addr - ((base + i.toUInt32) >>> 4)
        let bits := masked rel dispMask ||| (masked rel signBit <<< 3)
        let keep := masked w (~~~(encodedMask <<< shift))
        buf := store buf j (keep ||| (bits <<< shift)) fits
  return buf

private def signByte (b : UInt8) : Bool := b == 0 || b == 0xff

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
  let signBit : UInt32 := 0x1000000
  let dispMask : UInt32 := 0xffffff
  let high : UInt32 := if rel &&& signBit == 0 then 0 else ~~~dispMask
  return high ||| masked rel dispMask

private def x86 {n : Nat} (base : UInt32) (input : Buffer n) : Buffer n := Id.run do
  let callRel32 : UInt8 := 0xe8
  let jumpRel32 : UInt8 := 0xe9
  let historyModulus : Nat := 8 -- Track skipped opcodes in the last three bytes.
  let mut buf := input
  let mut next := 0
  let mut history := 0
  for i in [:n] do
    if i < next then continue
    if h : i + 5 ≤ n then
      let op := byte buf i (by omega)
      if op == callRel32 || op == jumpRel32 then
        let addr := word buf (i + 1) (by omega)
        if let some rel := x86Operand (base + i.toUInt32 + 5) addr history then
          buf := store buf (i + 1) rel (by omega)
          next := i + 5
          history := 0
        else history := (2 * history + 1) % historyModulus
      else history := (2 * history) % historyModulus
  return buf

private def riscvOpcodeRdMask : UInt32 := 0xfff

/-- Convert the big-endian absolute halfword index into the J-type
immediate, whose fields are ordered 20, 10:1, 11, 19:12. -/
private def jal (pc w : UInt32) : UInt32 :=
  let highNibbleMask : UInt32 := 0xf000
  let middleByteMask : UInt32 := 0xff
  let addr := (masked w highNibbleMask <<< 5) ||| (masked (w >>> 16) middleByteMask <<< 9) |||
    ((w >>> 24) <<< 1)
  let rel := addr - pc
  let imm20 := masked rel 0x100000 <<< 11
  let imm10to1 := masked rel 0x7fe <<< 20
  let imm11 := masked rel 0x800 <<< 9
  let imm19to12 := masked rel 0xff000
  masked w riscvOpcodeRdMask ||| imm20 ||| imm10to1 ||| imm11 ||| imm19to12

private def riscvStackPointer : UInt32 := 2

private def pairedReg (r : UInt32) : Bool := r != 0 && r != riscvStackPointer

/-- An encoded AUIPC uses x2 and packs the next instruction into its top
20 bits. Ordinary pairs on the wire escape coincidental matches in the
original bytes. Their address is a literal with no PC or sign adjustment. -/
private def riscv {n : Nat} (base : UInt32) (input : Buffer n) : Buffer n := Id.run do
  let opcodeMask : UInt32 := 0x7f
  let jalOpcode : UInt32 := 0x6f
  let auipcOpcode : UInt32 := 0x17
  let packedAuipc := (riscvStackPointer <<< 7) ||| auipcOpcode
  let regMask : UInt32 := 0x1f
  let linkReg : UInt32 := 1
  let altLinkReg : UInt32 := 5
  let fullWidthTag : UInt32 := 0x3
  let upperMask := ~~~riscvOpcodeRdMask
  let immSignBit : UInt32 := 0x800
  let mut buf := input
  let mut next := 0
  for i in [0:n:2] do
    if i < next then continue
    -- Even JAL conversion requires a complete eight-byte window.
    if h : i + 8 ≤ n then
      let w := word buf i (by omega)
      let pc := base + i.toUInt32
      let rd := (w >>> 7) &&& regMask
      if w &&& opcodeMask == jalOpcode && (rd == linkReg || rd == altLinkReg) then
        buf := store buf i (jal pc w) (by omega)
        next := i + 4
      else if w &&& opcodeMask == auipcOpcode then
        let second := word buf (i + 4) (by omega)
        if pairedReg rd then
          next := i + 6
          if second &&& fullWidthTag != fullWidthTag || (second >>> 15) &&& regMask != rd then
            continue
          let literal := masked w upperMask ||| (second >>> 20)
          buf := store buf i ((second <<< 12) ||| packedAuipc) (by omega)
          buf := store buf (i + 4) literal (by omega)
        else
          next := i + 4
          let rs := w >>> 27
          if rd != riscvStackPointer || (w >>> 12) &&& fullWidthTag != fullWidthTag ||
              !pairedReg rs then continue
          let rel := swapBytes second - pc
          -- The 12-bit immediate in the second instruction is signed.
          let upper := (rel + immSignBit) &&& upperMask
          buf := store buf i (upper ||| (rs <<< 7) ||| auipcOpcode) (by omega)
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
