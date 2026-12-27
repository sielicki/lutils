-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

-- UNIX compress packs up to eight little-endian codes per group. A
-- reset or a change of code width starts a fresh, byte-aligned group.
private def nextGroup (start pos width : Nat) : Nat :=
  let group := 8 * width
  start + (pos - start + group - 1) / group * group

private def uncompressBytes (input : ByteArray) : IO ByteArray := do
  if input.size < 3 || input[0]! != 0x1f || input[1]! != 0x9d then
    throw (IO.userError "not in compress format")
  let flags := input[2]!.toNat
  let limit := flags % 32
  if limit < 9 || limit > 16 || flags % 128 >= 32 then
    throw (IO.userError "invalid compress flags")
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
        else throw (IO.userError "invalid compress dictionary index")
      for i in [:count] do
        let value := out[base + i]!
        out := out.push value
    if previous < here && next < 2 ^ limit then
      entries := entries.push (previous, here - previous + 1)
    previous := here
  -- A final partial byte can contain padding, but an unfinished code
  -- with at least eight bits left indicates a truncated stream.
  if input.size * 8 > pos + 7 then throw (IO.userError "truncated compress code")
  return out

def runUncompress : Applet := TextApplet.run "uncompress [-c FILE...]" fun args => do
  let opts ← TextApplet.parse args ["-c", "--stdout"] []
  let files := operandsOrStdin opts.operands
  if !opts.has "-c" && !opts.has "--stdout" && files.any (· != "-") then
    throw (IO.userError "use -c to keep the input file and write to stdout")
  for file in files do
    writeStdout (← uncompressBytes (← readOperandBytes file))
  return exitOk

abbrev UncompressApplet := AppletTag "uncompress" runUncompress

end Lutils
