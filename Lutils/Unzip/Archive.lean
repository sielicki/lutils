-- SPDX-License-Identifier: Apache-2.0
/- Single-disk ZIP and ZIP64. All offsets and lengths are byte counts. -/
namespace Lutils.Unzip

private def badHeader := "invalid ZIP header"

private def little (data : ByteArray) (pos width : Nat) : Except String Nat := do
  let mut n := 0
  for i in [:width] do
    let some byte := data[pos + i]? | throw badHeader
    n := n + (byte.toNat <<< (8 * i))
  return n

#guard (little "PK\x03\x04".toUTF8 0 4).toOption == some 0x04034b50
#guard (little "PK".toUTF8 0 4).toOption.isNone

private structure Directory where
  count : Nat
  start : Nat
  stop : Nat
  base : Nat

-- The archive can have a prepended executable. Directory and local offsets
-- use the same origin, determined by the physical end of the directory.
private def directory (count size offset stop : Nat) : Except String Directory := do
  if count * 46 > size || offset + size > stop then throw badHeader
  return ⟨count, stop - size, stop, stop - size - offset⟩

-- The locator is relative to the archive origin. Find the record immediately
-- before it, including any extensible data, and check both relative offsets.
private def wideDirectory (data : ByteArray) (locator : Nat) : Except String Directory := do
  unless (← little data (locator + 4) 4) == 0 && (← little data (locator + 16) 4) == 1 do
    throw badHeader
  let relative ← little data (locator + 8) 8
  if relative + 56 > locator then throw badHeader
  for extra in [:(locator - (relative + 56) + 1)] do
    let record := locator - 56 - extra
    if data[record]? != some 0x50 then continue
    unless (← little data record 4) == 0x06064b50 &&
        (← little data (record + 4) 8) == 44 + extra do continue
    let count ← little data (record + 32) 8
    let size ← little data (record + 40) 8
    let offset ← little data (record + 48) 8
    unless offset + size == relative && (← little data (record + 16) 8) == 0 &&
        count == (← little data (record + 24) 8) do continue
    return ← directory count size offset record
  throw badHeader

private def readDirectory (data : ByteArray) (pos : Nat) : Except String Directory := do
  if (← little data (pos + 4) 4) != 0 then throw badHeader
  if pos ≥ 20 && data[pos - 20]? == some 0x50 then
    let locator := pos - 20
    if (← little data locator 4) == 0x07064b50 then
      return ← wideDirectory data locator
  let count ← little data (pos + 10) 2
  if count != (← little data (pos + 8) 2) then throw badHeader
  directory count (← little data (pos + 12) 4) (← little data (pos + 16) 4) pos

private def findDirectory (data : ByteArray) : Except String Directory := do
  -- A comment can contain a complete end record. Keep looking past apparent
  -- empty or prefixed archives for the directory that encloses the comment.
  let mut found : Option Directory := none
  if data.size ≥ 22 then
    for comment in [:(min 65535 (data.size - 22) + 1)] do
      let pos := data.size - 22 - comment
      if data[pos]? != some 0x50 then continue
      if (← little data pos 4) == 0x06054b50 && (← little data (pos + 20) 2) == comment then
        let .ok dir := readDirectory data pos | continue
        if dir.count == 0 then
          if dir.start == dir.stop && found.isNone then found := some dir
        else
          if dir.base == 0 then return dir
          found := some dir
  if let some dir := found then return dir
  throw "cannot open ZIP archive"

-- Only fields with a saturated short value occupy space in the ZIP64 extra.
private def zip64Extra (extra : ByteArray) : Except String ByteArray := do
  let mut pos := 0
  for _ in [:extra.size / 4] do
    let tag ← little extra pos 2
    let stop := pos + 4 + (← little extra (pos + 2) 2)
    if stop > extra.size then throw badHeader
    if tag == 1 then return extra.extract (pos + 4) stop
    pos := stop
  throw badHeader

structure Member where
  name : ByteArray
  flags : Nat
  method : Nat
  crc : UInt32
  compressed : Nat
  size : Nat
  modified : Nat
  unixMode : Option Nat

private structure Header extends Member where
  offset : Nat
  next : Nat
  wide : Bool

-- Both header formats share the fields from the flags through the extra length.
private def header (data : ByteArray) (pos : Nat) (central : Bool) : Except String Header := do
  let signature := if central then 0x02014b50 else 0x04034b50
  unless (← little data pos 4) == signature do throw badHeader
  let fields := pos + (if central then 8 else 6)
  let flags ← little data fields 2
  let method ← little data (fields + 2) 2
  let modified ← little data (fields + 4) 4
  let unixMode ← if central && data[pos + 5]? == some 3 then
      some <$> little data (pos + 40) 2
    else pure none
  let crc := (← little data (fields + 8) 4).toUInt32
  let mut compressed ← little data (fields + 12) 4
  let mut size ← little data (fields + 16) 4
  let start := pos + (if central then 46 else 30)
  let extra := start + (← little data (fields + 20) 2)
  let stop := extra + (← little data (fields + 22) 2)
  let comment ← if central then little data (pos + 32) 2 else pure 0
  if stop + comment > data.size then throw badHeader
  let name := data.extract start extra
  if name.isEmpty || name.data.contains 0 then throw "invalid ZIP filename"
  let mut disk ← if central then little data (pos + 34) 2 else pure 0
  let mut offset ← if central then little data (pos + 42) 4 else pure 0
  let wide := size == 0xffffffff || compressed == 0xffffffff
  if wide || offset == 0xffffffff || disk == 0xffff then
    let values ← zip64Extra (data.extract extra stop)
    let mut i := 0
    if size == 0xffffffff then
      size ← little values i 8
      i := i + 8
    if compressed == 0xffffffff then
      compressed ← little values i 8
      i := i + 8
    if offset == 0xffffffff then
      offset ← little values i 8
      i := i + 8
    if disk == 0xffff then disk ← little values i 4
  if disk != 0 then throw badHeader
  return { name, flags, method, crc, compressed, size, modified, unixMode, offset,
           next := stop + comment, wide }

-- Streaming writers can omit the signature, even if the CRC equals it.
private def descriptorEnd (data : ByteArray) (pos : Nat) (entry : Member) (wide : Bool) :
    Except String Nat := do
  let width := if wide then 8 else 4
  for skip in [0, 4] do
    if skip == 4 && (← little data pos 4) != 0x08074b50 then break
    let p := pos + skip
    if (← little data p 4) == entry.crc.toNat &&
        (← little data (p + 4) width) == entry.compressed &&
        (← little data (p + 4 + width) width) == entry.size then
      return p + 4 + 2 * width
  throw badHeader

/-- Return each member and the start of its compressed bytes in physical order.
Check all ranges before decoding so no payload can reuse another member's bytes. -/
def members (data : ByteArray) : Except String (Array (Member × Nat)) := do
  let dir ← findDirectory data
  let mut pos := dir.start
  let mut records : List Header := []
  for _ in [:dir.count] do
    let entry ← header data pos true
    if entry.next > dir.stop then throw badHeader
    records := entry :: records
    pos := entry.next
  if pos != dir.stop then throw badHeader
  let mut result : Array (Member × Nat) := #[]
  let mut previous := dir.base
  for entry in records.mergeSort (fun a b => a.offset ≤ b.offset) do
    let start := dir.base + entry.offset
    if start < previous || start + 30 > dir.start then throw badHeader
    let file ← header data start false
    unless file.name == entry.name && file.flags == entry.flags && file.method == entry.method do
      throw badHeader
    let stop := file.next + entry.compressed
    if stop > dir.start then throw badHeader
    if entry.flags &&& 8 != 0 then
      previous ← descriptorEnd data stop entry.toMember (file.wide || entry.wide)
      if previous > dir.start then throw badHeader
    else
      unless file.crc == entry.crc && file.compressed == entry.compressed &&
          file.size == entry.size do throw badHeader
      previous := stop
    result := result.push (entry.toMember, file.next)
  return result

#guard (members ("PK\x05\x06".toUTF8 ++ ByteArray.mk (Array.replicate 18 0))).toOption.map
  Array.size == some 0
#guard (members "PK\x05\x06".toUTF8).toOption.isNone

end Lutils.Unzip
