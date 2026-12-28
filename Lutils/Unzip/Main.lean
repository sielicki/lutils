-- SPDX-License-Identifier: Apache-2.0
import Lutils.Compression.Bzip2Decode
import Lutils.Compression.Inflate
import Lutils.Compression.Lzma
import Lutils.Compression.Xz
import Lutils.Compression.Zstd
import Lutils.Shared.Calendar
import Lutils.Shared.Filesystem
import Lutils.Shared.LegacySum
import Lutils.Shared.TextApplet
import Lutils.Tar.Member
import Lutils.Unzip.Output
import Std.Data.HashSet

namespace Lutils
namespace Unzip

private def badData := "invalid ZIP data"

@[match_pattern] private def Method.stored := 0
@[match_pattern] private def Method.deflate := 8
@[match_pattern] private def Method.bzip2 := 12
@[match_pattern] private def Method.lzma := 14
@[match_pattern] private def Method.legacyZstd := 20
@[match_pattern] private def Method.zstd := 93
@[match_pattern] private def Method.xz := 95

-- Encryption, strong encryption and masked local header values.
private def encryptionFlags := 0x2041
private def lzmaEndMarkerFlag := 0x0002
private def lzmaLengthOffset := 2
private def lzmaPropertiesOffset := 4
private def lzmaPropertiesBytes := 5
private def lzmaHeaderBytes := lzmaPropertiesOffset + lzmaPropertiesBytes
private def lzmaSizeBytes := 8
private def lzmaUnknownSize := 0xffffffffffffffff

-- ZIP puts a version and a property length before the five LZMA
-- properties. LZMA-alone puts the size after them. An unknown size makes the
-- decoder require the end marker advertised by ZIP general-purpose bit 1.
private def zipLzma (entry : Member) (payload : ByteArray) : Except String ByteArray := do
  if payload.size < lzmaHeaderBytes ||
      payload[lzmaLengthOffset]? != some lzmaPropertiesBytes.toUInt8 ||
      payload[lzmaLengthOffset + 1]? != some 0 then throw badData
  let size := if entry.flags &&& lzmaEndMarkerFlag == 0 then entry.size else lzmaUnknownSize
  let mut header := payload.extract lzmaPropertiesOffset lzmaHeaderBytes
  for i in [:lzmaSizeBytes] do header := header.push (size >>> (bitsPerByte * i)).toUInt8
  Compression.lzmaDecode
    (payload.copySlice lzmaHeaderBytes header header.size (payload.size - lzmaHeaderBytes) false)

-- Each decoder sees exactly this member's payload, excluding any descriptor.
private def unpack (entry : Member) (payload : ByteArray) : Except String ByteArray := do
  if entry.flags &&& encryptionFlags != 0 || payload.size != entry.compressed then throw badData
  match entry.method with
  | Method.stored => return payload
  | Method.deflate =>
    let (bytes, stop) ← Compression.inflate payload 0
    if stop != payload.size then throw badData
    return bytes
  | Method.bzip2 => Compression.bzip2Decode payload
  | Method.lzma => zipLzma entry payload
  | Method.legacyZstd | Method.zstd => Compression.zstdDecode payload
  | Method.xz => Compression.xzDecode payload
  | _ => throw badData

def Member.contents (entry : Member) (data : ByteArray) (start : Nat) : Except String ByteArray :=
  match unpack entry (data.extract start (start + entry.compressed)) with
  | .error _ => .error badData
  | .ok bytes =>
    if bytes.size = entry.size ∧ LegacySum.crc32b bytes = entry.crc then .ok bytes
    else .error badData

/-- A member must pass both checks before testing, printing or extraction. -/
theorem Member.contents_valid (entry : Member) (data bytes : ByteArray) (start : Nat)
    (h : entry.contents data start = .ok bytes) :
    bytes.size = entry.size ∧ LegacySum.crc32b bytes = entry.crc := by
  unfold Member.contents at h
  split at h
  · contradiction
  · split at h
    · rename_i valid
      cases h
      exact valid
    · contradiction

#guard
  let stored : Member := ⟨"a".toUTF8, 0, 0, 0xcbf43926, 9, 9, 0, none⟩
  (stored.contents "_123456789!".toUTF8 1).toOption == some "123456789".toUTF8 &&
    (stored.contents "123456788".toUTF8 0).toOption.isNone

#guard
  let empty : Member := ⟨"b".toUTF8, 0, 8, 0, 2, 0, 0, none⟩
  (empty.contents (ByteArray.mk #[3, 0]) 0).toOption == some ByteArray.empty

#guard
  let empty : Member := ⟨"c".toUTF8, 0, 14, 0, 14, 0, 0, none⟩
  let marked := { empty with flags := 2 }
  let payload := ByteArray.mk #[9, 4, 5, 0, 0x5d, 0, 0, 128, 0, 0, 0, 0, 0, 0]
  (empty.contents payload 0).toOption == some ByteArray.empty &&
    (marked.contents payload 0).toOption.isNone

private def extract (data : ByteArray) (plan : Plan) (quiet : Bool) : IO Unit := do
  let stamp := (← Calendar.now).toNat.toUInt64
  let mask := (← Filesystem.currentMask).toNat
  let attrs := fun (target : Target) => Tar.metadata target.mode.toNat mask (some stamp)
  let mut created : Std.HashSet String := {}
  -- Create explicit directories privately before any implicit parent lookup
  -- could create them with broader permissions. Keep progress in archive order.
  for dir in plan.directories do
    discard <| IO.ofExcept (dir.entry.contents data dir.start)
    if ← Tar.install dir.path .directory then created := created.insert dir.name
  for target in plan.entries do
    if target.directory then
      if !quiet && created.contains target.name then IO.println s!"   creating: {target.name}"
    else
      let bytes ← IO.ofExcept (target.entry.contents data target.start)
      discard <| Tar.install target.path (.file bytes (attrs target))
      unless quiet do IO.println s!"  inflating: {target.name}"
  for dir in plan.directories.reverse do
    if created.contains dir.name then discard <| Tar.install dir.path (.finishDirectory (attrs dir))

private def summaryGapWidth := 21
private def hideSummaryLevel := 2

private def listEntries (entries : Array (Member × Nat)) (count : Nat) (summary : Bool) : IO Unit := do
  if summary then
    IO.println "  Length      Date    Time    Name"
    IO.println "---------  ---------- -----   ----"
  let mut total := 0
  for (entry, _) in entries do
    IO.println entry.listing
    total := total + entry.size
  if summary then
    let gap := TextApplet.spaces summaryGapWidth
    IO.println (" --------" ++ gap ++ "-------")
    IO.println (padLeft lengthColumnWidth ' ' (toString total) ++ gap ++ s!"{count} files")

end Unzip

def runUnzip : Applet := TextApplet.run "unzip [-l | -p | -t] [-q] ARCHIVE [MEMBER]..." fun args => do
  let opts ← IO.ofExcept (Unzip.parse args)
  let data ← readOperandBytes opts.archive
  let entries ← IO.ofExcept (Unzip.members data)
  let selected := if opts.names.isEmpty then entries
    else entries.filter (fun pair => opts.names.contains pair.1.name)
  if opts.quiet == 0 && (opts.action == .listing || opts.action == .extract) then
    IO.println s!"Archive:  {Unzip.printable opts.archive}"
  match opts.action with
  | .listing => Unzip.listEntries selected entries.size (opts.quiet < Unzip.hideSummaryLevel)
  | .extract => Unzip.extract data (← IO.ofExcept (Unzip.targets selected)) (opts.quiet != 0)
  | .stdout | .test =>
    for (entry, start) in selected do
      let bytes ← IO.ofExcept (entry.contents data start)
      if opts.action == .stdout then writeStdout bytes
  return exitOk

abbrev UnzipApplet := AppletTag "unzip" runUnzip

end Lutils
