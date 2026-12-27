-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli
import Lutils.Shared.RoundUp
import Lutils.Shared.TextApplet

namespace Lutils
namespace Uncompress

-- UNIX compress packs up to eight little-endian codes per group. A
-- reset or a change of code width starts a fresh, byte-aligned group.
def nextGroup (start pos width : Nat) : Nat :=
  let group := 8 * width
  start + ceilDiv (pos - start) group * group

/-- A reset or width change advances to a group boundary without skipping a full group. -/
theorem nextGroup_spec (start pos width : Nat) (started : start ≤ pos) (positive : 0 < width) :
    pos ≤ nextGroup start pos width ∧ nextGroup start pos width < pos + 8 * width ∧
      8 * width ∣ nextGroup start pos width - start := by
  have bounds := ceilDiv_bounds (pos - start) (show 0 < 8 * width by omega)
  dsimp only [nextGroup]
  refine ⟨by omega, by omega, ceilDiv (pos - start) (8 * width), ?_⟩
  rw [Nat.mul_comm (8 * width)]
  omega

def decode (input : ByteArray) : Except String ByteArray := do
  let flags ← match input[0]?, input[1]?, input[2]? with
    | some 0x1f, some 0x9d, some byte => pure byte.toNat
    | _, _, _ => throw "not in compress format"
  let limit := flags % 32
  if limit < 9 || limit > 16 || flags % 128 >= 32 then
    throw "invalid compress flags"
  let reset := flags >= 128
  let first := if reset then 257 else 256
  let mut width := 9
  let mut pos := 24
  let mut start := pos
  let mut out := ByteArray.empty
  -- Each entry names a completed phrase and the first byte after it.
  -- Store slices of the output instead of copies of their contents.
  let mut entries : Array (Nat × Nat) := #[]
  let mut previous := 0
  while pos + width <= input.size * 8 do
    let next := first + entries.size
    if next == 2 ^ width && width < limit then
      pos := nextGroup start pos width
      start := pos
      width := width + 1
      continue
    let atByte := pos / 8
    let get := fun i => (input.data.getD (atByte + i) 0).toNat
    let word := get 0 + 256 * get 1 + 65536 * get 2
    let code := (word >>> (pos % 8)) % (2 ^ width)
    pos := pos + width
    if code == 256 && reset then
      pos := nextGroup start pos width
      start := pos
      width := 9
      entries := #[]
      previous := out.size
      continue
    let here := out.size
    if code < 256 then
      out := out.push code.toUInt8
    else
      let (base, count) ←
        if code == next && previous < here then pure (previous, here - previous + 1)
        else if let some entry := entries[code - first]? then pure entry
        else throw "invalid compress dictionary index"
      for i in [:count] do
        let some value := out[base + i]? | throw "invalid compress dictionary index"
        out := out.push value
    if previous < here && next < 2 ^ limit then
      entries := entries.push (previous, here - previous + 1)
    previous := here
  -- A final partial byte can contain padding, but an unfinished code
  -- with at least eight bits left indicates a truncated stream.
  if input.size * 8 > pos + 7 then throw "truncated compress code"
  return out

open scoped TextApplet in
def parseFiles (args : List String) : Except String (List String) := do
  let opts ← cli% args ["-c", "--stdout"]
  let files := operandsOrStdin opts.operands
  if !opts.has "-c" && !opts.has "--stdout" && files.any (· != "-") then
    throw "use -c to keep the input file and write to stdout"
  return files

#guard parseFiles [] = .ok ["-"]
#guard parseFiles ["-", "a.Z"] = .error "use -c to keep the input file and write to stdout"
#guard parseFiles ["a.Z", "-x"] = .error "unsupported option: '-x'"
#guard parseFiles ["--stdout", "a.Z", "--", "-c"] = .ok ["a.Z", "-c"]

-- Codes 65, 257, 258 copy from the growing output. A reset discards the group padding.
#guard decode (ByteArray.mk #[0x1f, 0x9d, 0x90, 65, 2, 10, 4]) = .ok "AAAAAA".toUTF8
#guard decode (ByteArray.mk #[0x1f, 0x9d, 0x90, 65, 0, 2, 0, 0, 0, 0, 0, 0, 66, 2, 2]) =
  .ok "ABBB".toUTF8
#guard decode (ByteArray.mk #[0x1f, 0x9d]) = .error "not in compress format"
#guard decode (ByteArray.mk #[0x1f, 0x9d, 0x98]) = .error "invalid compress flags"
#guard decode (ByteArray.mk #[0x1f, 0x9d, 0x90, 65]) = .error "truncated compress code"
#guard decode (ByteArray.mk #[0x1f, 0x9d, 0x90, 255, 1]) = .error "invalid compress dictionary index"

end Uncompress

def runUncompress : Applet := TextApplet.run "uncompress [-c FILE...]" fun args => do
  let files ← IO.ofExcept (Uncompress.parseFiles args)
  for file in files do
    let input ← readOperandBytes file
    writeStdout (← IO.ofExcept (Uncompress.decode input))
  return exitOk

abbrev UncompressApplet := AppletTag "uncompress" runUncompress

end Lutils
