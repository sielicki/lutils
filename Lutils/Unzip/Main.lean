-- SPDX-License-Identifier: Apache-2.0
import Lutils.Compression.Bzip2Decode
import Lutils.Compression.Inflate
import Lutils.Compression.Lzma
import Lutils.Compression.Xz
import Lutils.Compression.Zstd
import Lutils.Shared.Calendar
import Lutils.Shared.LegacySum
import Lutils.Shared.ProofGuard
import Lutils.Shared.TextApplet
import Lutils.Unzip.Output
import Std.Data.HashSet

namespace Lutils
namespace Unzip

private def badData := "invalid ZIP data"

-- ZIP method 14 puts a version and a property length before the five LZMA
-- properties. LZMA-alone puts the size after them. An unknown size makes the
-- decoder require the end marker advertised by ZIP general-purpose bit 1.
private def zipLzma (entry : Member) (payload : ByteArray) : Except String ByteArray := do
  if payload.size < 9 || payload[2]? != some 5 || payload[3]? != some 0 then throw badData
  let size := if entry.flags &&& 2 == 0 then entry.size else 0xffffffffffffffff
  let mut header := payload.extract 4 9
  for i in [:8] do header := header.push (size >>> (8 * i)).toUInt8
  Compression.lzmaDecode (payload.copySlice 9 header header.size (payload.size - 9) false)

-- Each decoder sees exactly this member's payload, excluding any descriptor.
private def unpack (entry : Member) (payload : ByteArray) : Except String ByteArray := do
  if entry.flags &&& 0x2041 != 0 || payload.size != entry.compressed then throw badData
  match entry.method with
  | 0 => return payload
  | 8 =>
    let (bytes, stop) ← Compression.inflate payload 0
    if stop != payload.size then throw badData
    return bytes
  | 12 => Compression.bzip2Decode payload
  | 14 => zipLzma entry payload
  | 20 | 93 => Compression.zstdDecode payload
  | 95 => Compression.xzDecode payload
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

#guard_proofs Member.contents_valid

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

-- Share tar's descriptor-relative, no-follow lookup and exclusive file creation.
@[extern "lu_tar_member"] private opaque installRaw (name source : @& Array String)
    (target : @& String) (contents : @& ByteArray) (mode : UInt32) (mtime : UInt64)
    (kind : UInt8) : IO Bool

private inductive Operation where
  | file (data : ByteArray)
  | directory
  | finishDirectory

private def install (target : Target) (stamp : UInt64) (op : Operation) : IO Bool :=
  let (kind, bytes) : UInt8 × ByteArray := match op with
    | .file data => (0, data)
    | .directory => (3, ByteArray.empty)
    | .finishDirectory => (4, ByteArray.empty)
  installRaw target.path.parts.toArray #[] "" bytes target.mode stamp kind

private def extract (data : ByteArray) (plan : Plan) (quiet : Bool) : IO Unit := do
  let stamp := (← Calendar.now).toNat.toUInt64
  let mut created : Std.HashSet String := {}
  -- Create explicit directories privately before any implicit parent lookup
  -- could create them with broader permissions. Keep progress in archive order.
  for dir in plan.directories do
    discard <| IO.ofExcept (dir.entry.contents data dir.start)
    if ← install dir stamp .directory then created := created.insert dir.name
  for target in plan.entries do
    if target.directory then
      if !quiet && created.contains target.name then IO.println s!"   creating: {target.name}"
    else
      let bytes ← IO.ofExcept (target.entry.contents data target.start)
      discard <| install target stamp (.file bytes)
      unless quiet do IO.println s!"  inflating: {target.name}"
  for dir in plan.directories.reverse do
    if created.contains dir.name then discard <| install dir stamp .finishDirectory

private def listEntries (entries : Array (Member × Nat)) (count : Nat) (summary : Bool) : IO Unit := do
  if summary then
    IO.println "  Length      Date    Time    Name"
    IO.println "---------  ---------- -----   ----"
  let mut total := 0
  for (entry, _) in entries do
    IO.println entry.listing
    total := total + entry.size
  if summary then
    let gap := TextApplet.spaces 21
    IO.println (" --------" ++ gap ++ "-------")
    IO.println (padLeft 9 ' ' (toString total) ++ gap ++ s!"{count} files")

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
  | .listing => Unzip.listEntries selected entries.size (opts.quiet < 2)
  | .extract => Unzip.extract data (← IO.ofExcept (Unzip.targets selected)) (opts.quiet != 0)
  | .stdout | .test =>
    for (entry, start) in selected do
      let bytes ← IO.ofExcept (entry.contents data start)
      if opts.action == .stdout then writeStdout bytes
  return exitOk

abbrev UnzipApplet := AppletTag "unzip" runUnzip

end Lutils
