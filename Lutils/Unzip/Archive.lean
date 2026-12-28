-- SPDX-License-Identifier: Apache-2.0
/- Single-disk ZIP and ZIP64. All offsets and lengths are byte counts. -/
namespace Lutils.Unzip

private def badHeader := "invalid ZIP header"

def bitsPerByte := 8

private def signatureBytes := 4
private def signatureFirstByte : UInt8 := 0x50 -- 'P'

private def little (data : ByteArray) (pos width : Nat) : Except String Nat := do
  let mut n := 0
  for i in [:width] do
    let some byte := data[pos + i]? | throw badHeader
    n := n + (byte.toNat <<< (bitsPerByte * i))
  return n

#guard (little "PK\x03\x04".toUTF8 0 4).toOption == some 0x04034b50
#guard (little "PK".toUTF8 0 4).toOption.isNone

-- Byte offset from a record's start and the width of its little-endian field.
private structure ZipField where
  offset : Nat
  width : Nat

private def readField (data : ByteArray) (base : Nat) (field : ZipField) : Except String Nat :=
  little data (base + field.offset) field.width

private def Central.signature := 0x02014b50
private def Central.fixedBytes := 46
private def Central.hostOffset := 5
private def Central.unixHost : UInt8 := 3
private def Central.flagsOffset := 8
private def Central.commentLength : ZipField := ⟨32, 2⟩
private def Central.disk : ZipField := ⟨34, 2⟩
private def Central.unixMode : ZipField := ⟨40, 2⟩
private def Central.localOffset : ZipField := ⟨42, 4⟩

private structure Directory where
  count : Nat
  start : Nat
  stop : Nat
  base : Nat

-- The archive can have a prepended executable. Directory and local offsets
-- use the same origin, determined by the physical end of the directory.
private def directory (count size offset stop : Nat) : Except String Directory := do
  if count * Central.fixedBytes > size || offset + size > stop then throw badHeader
  return ⟨count, stop - size, stop, stop - size - offset⟩

private def Locator.signature := 0x07064b50
private def Locator.bytes := 20
private def Locator.disk : ZipField := ⟨4, 4⟩
private def Locator.recordOffset : ZipField := ⟨8, 8⟩
private def Locator.diskCount : ZipField := ⟨16, 4⟩

private def Zip64End.signature := 0x06064b50
private def Zip64End.length : ZipField := ⟨4, 8⟩
private def Zip64End.diskNumbers : ZipField := ⟨16, 8⟩
private def Zip64End.diskEntries : ZipField := ⟨24, 8⟩
private def Zip64End.totalEntries : ZipField := ⟨32, 8⟩
private def Zip64End.directorySize : ZipField := ⟨40, 8⟩
private def Zip64End.directoryOffset : ZipField := ⟨48, 8⟩
private def Zip64End.fixedBytes := 56
-- The length excludes the signature and the length field itself.
private def Zip64End.bodyBytes := Zip64End.fixedBytes - signatureBytes - Zip64End.length.width

-- The locator is relative to the archive origin. Find the record immediately
-- before it, including any extensible data, and check both relative offsets.
private def wideDirectory (data : ByteArray) (locator : Nat) : Except String Directory := do
  let locate := readField data locator
  unless (← locate Locator.disk) == 0 && (← locate Locator.diskCount) == 1 do
    throw badHeader
  let relative ← locate Locator.recordOffset
  if relative + Zip64End.fixedBytes > locator then throw badHeader
  for extra in [:(locator - (relative + Zip64End.fixedBytes) + 1)] do
    let record := locator - Zip64End.fixedBytes - extra
    if data[record]? != some signatureFirstByte then continue
    let read := readField data record
    unless (← little data record signatureBytes) == Zip64End.signature &&
        (← read Zip64End.length) == Zip64End.bodyBytes + extra do continue
    let count ← read Zip64End.totalEntries
    let size ← read Zip64End.directorySize
    let offset ← read Zip64End.directoryOffset
    unless offset + size == relative && (← read Zip64End.diskNumbers) == 0 &&
        count == (← read Zip64End.diskEntries) do continue
    return ← directory count size offset record
  throw badHeader

private def EndRecord.signature := 0x06054b50
private def EndRecord.diskNumbers : ZipField := ⟨4, 4⟩
private def EndRecord.diskEntries : ZipField := ⟨8, 2⟩
private def EndRecord.totalEntries : ZipField := ⟨10, 2⟩
private def EndRecord.directorySize : ZipField := ⟨12, 4⟩
private def EndRecord.directoryOffset : ZipField := ⟨16, 4⟩
private def EndRecord.commentLength : ZipField := ⟨20, 2⟩
private def EndRecord.fixedBytes := 22
private def EndRecord.maxCommentBytes := 0xffff

private def readDirectory (data : ByteArray) (pos : Nat) : Except String Directory := do
  let read := readField data pos
  if (← read EndRecord.diskNumbers) != 0 then throw badHeader
  if pos ≥ Locator.bytes && data[pos - Locator.bytes]? == some signatureFirstByte then
    let locator := pos - Locator.bytes
    if (← little data locator signatureBytes) == Locator.signature then
      return ← wideDirectory data locator
  let count ← read EndRecord.totalEntries
  if count != (← read EndRecord.diskEntries) then throw badHeader
  directory count (← read EndRecord.directorySize) (← read EndRecord.directoryOffset) pos

private def findDirectory (data : ByteArray) : Except String Directory := do
  -- A comment can contain a complete end record. Keep looking past apparent
  -- empty or prefixed archives for the directory that encloses the comment.
  let mut found : Option Directory := none
  if data.size ≥ EndRecord.fixedBytes then
    let last := data.size - EndRecord.fixedBytes
    for comment in [:(min EndRecord.maxCommentBytes last + 1)] do
      let pos := last - comment
      if data[pos]? != some signatureFirstByte then continue
      if (← little data pos signatureBytes) == EndRecord.signature &&
          (← readField data pos EndRecord.commentLength) == comment then
        let .ok dir := readDirectory data pos | continue
        if dir.count == 0 then
          if dir.start == dir.stop && found.isNone then found := some dir
        else
          if dir.base == 0 then return dir
          found := some dir
  if let some dir := found then return dir
  throw "cannot open ZIP archive"

private def Extra.tag : ZipField := ⟨0, 2⟩
private def Extra.length : ZipField := ⟨2, 2⟩
private def Extra.headerBytes := 4
private def Extra.zip64Tag := 0x0001

-- Only fields with a saturated short value occupy space in the ZIP64 extra.
private def zip64Extra (extra : ByteArray) : Except String ByteArray := do
  let mut pos := 0
  for _ in [:extra.size / Extra.headerBytes] do
    let tag ← readField extra pos Extra.tag
    let start := pos + Extra.headerBytes
    let stop := start + (← readField extra pos Extra.length)
    if stop > extra.size then throw badHeader
    if tag == Extra.zip64Tag then return extra.extract start stop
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

private def Local.signature := 0x04034b50
private def Local.fixedBytes := 30
private def Local.flagsOffset := 6

-- In both header formats these offsets are relative to the flags field.
private def SharedFields.flags : ZipField := ⟨0, 2⟩
private def SharedFields.method : ZipField := ⟨2, 2⟩
private def SharedFields.modified : ZipField := ⟨4, 4⟩
private def SharedFields.crc : ZipField := ⟨8, 4⟩
private def SharedFields.compressed : ZipField := ⟨12, 4⟩
private def SharedFields.size : ZipField := ⟨16, 4⟩
private def SharedFields.nameLength : ZipField := ⟨20, 2⟩
private def SharedFields.extraLength : ZipField := ⟨22, 2⟩

private def zip64Sentinel := 0xffffffff
private def zip64DiskSentinel := 0xffff
private def zip64ValueBytes := 8
private def zip64DiskBytes := 4

private def header (data : ByteArray) (pos : Nat) (central : Bool) : Except String Header := do
  let signature := if central then Central.signature else Local.signature
  unless (← little data pos signatureBytes) == signature do throw badHeader
  let fields := pos + (if central then Central.flagsOffset else Local.flagsOffset)
  let read := readField data fields
  let flags ← read SharedFields.flags
  let method ← read SharedFields.method
  let modified ← read SharedFields.modified
  let unixMode ← if central && data[pos + Central.hostOffset]? == some Central.unixHost then
      some <$> readField data pos Central.unixMode
    else pure none
  let crc := (← read SharedFields.crc).toUInt32
  let mut compressed ← read SharedFields.compressed
  let mut size ← read SharedFields.size
  let start := pos + (if central then Central.fixedBytes else Local.fixedBytes)
  let extra := start + (← read SharedFields.nameLength)
  let stop := extra + (← read SharedFields.extraLength)
  let comment ← if central then readField data pos Central.commentLength else pure 0
  if stop + comment > data.size then throw badHeader
  let name := data.extract start extra
  if name.isEmpty || name.data.contains 0 then throw "invalid ZIP filename"
  let mut disk ← if central then readField data pos Central.disk else pure 0
  let mut offset ← if central then readField data pos Central.localOffset else pure 0
  let wide := size == zip64Sentinel || compressed == zip64Sentinel
  if wide || offset == zip64Sentinel || disk == zip64DiskSentinel then
    let values ← zip64Extra (data.extract extra stop)
    let mut i := 0
    if size == zip64Sentinel then
      size ← little values i zip64ValueBytes
      i := i + zip64ValueBytes
    if compressed == zip64Sentinel then
      compressed ← little values i zip64ValueBytes
      i := i + zip64ValueBytes
    if offset == zip64Sentinel then
      offset ← little values i zip64ValueBytes
      i := i + zip64ValueBytes
    if disk == zip64DiskSentinel then disk ← little values i zip64DiskBytes
  if disk != 0 then throw badHeader
  return { name, flags, method, crc, compressed, size, modified, unixMode, offset,
           next := stop + comment, wide }

private def descriptorFlag := 0x0008
private def descriptorSignature := 0x08074b50

-- Streaming writers can omit the signature, even if the CRC equals it.
private def descriptorEnd (data : ByteArray) (pos : Nat) (entry : Member) (wide : Bool) :
    Except String Nat := do
  let width := if wide then zip64ValueBytes else SharedFields.size.width
  for skip in [0, signatureBytes] do
    if skip == signatureBytes && (← little data pos signatureBytes) != descriptorSignature then
      break
    let p := pos + skip
    let sizes := p + SharedFields.crc.width
    if (← little data p SharedFields.crc.width) == entry.crc.toNat &&
        (← little data sizes width) == entry.compressed &&
        (← little data (sizes + width) width) == entry.size then
      return sizes + 2 * width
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
    if start < previous || start + Local.fixedBytes > dir.start then throw badHeader
    let file ← header data start false
    unless file.name == entry.name && file.flags == entry.flags && file.method == entry.method do
      throw badHeader
    let stop := file.next + entry.compressed
    if stop > dir.start then throw badHeader
    if entry.flags &&& descriptorFlag != 0 then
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
