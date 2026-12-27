-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils
namespace Blkid

structure Volume where
  kind : String
  label : ByteArray
  uuid : ByteArray

-- Inspect the low byte of each little-endian feature word. Ext4 flags
-- take precedence over the journal flag, which ext3 also sets.
private def extKind (compat incompat readOnly : UInt8) : String :=
  if (incompat &&& 0xc0) != 0 || (readOnly &&& 0x28) != 0 then "ext4"
  else if (compat &&& 4) != 0 then "ext3" else "ext2"

def probe? (data : ByteArray) : Option Volume :=
  if 512 ≤ data.size ∧ data.extract 0 4 == "XFSB".toUTF8 then
    some ⟨"xfs", data.extract 108 120, data.extract 32 48⟩
  else if h : 1536 ≤ data.size then
    -- The ext superblock starts at byte 1024.
    if data[1024 + 56] != 0x53 || data[1024 + 57] != 0xef then none
    else
      let kind := extKind data[1024 + 92] data[1024 + 96] data[1024 + 100]
      some ⟨kind, data.extract (1024 + 120) (1024 + 136), data.extract (1024 + 104) (1024 + 120)⟩
  else none

/-- A successful probe always returns complete UUID and label fields. -/
theorem probe_fields {data : ByteArray} {v : Volume} (found : probe? data = some v) :
    v.uuid.size = 16 ∧ ((512 ≤ data.size ∧ v.label.size = 12) ∨
      (1536 ≤ data.size ∧ v.label.size = 16)) := by
  unfold probe? at found
  split at found
  · cases found
    simp only [ByteArray.size_extract]
    omega
  · split at found
    · split at found
      · contradiction
      · cases found
        simp only [ByteArray.size_extract]
        omega
    · contradiction

def cleanLabel (bytes : List UInt8) : List UInt8 :=
  let raw := bytes.takeWhile (· != 0)
  (raw.reverse.dropWhile (fun b => isAsciiSpace (Char.ofNat b.toNat))).reverse

/-- Padding after the first NUL cannot affect the displayed label. -/
theorem cleanLabel_nul (before after : List UInt8) :
    cleanLabel (before ++ 0 :: after) = cleanLabel before := by
  have h : (before ++ 0 :: after).takeWhile (· != 0) = before.takeWhile (· != 0) := by
    induction before with
    | nil => rfl
    | cons b bs ih => simp only [List.cons_append, List.takeWhile, ih]
  simp only [cleanLabel, h]

private def volumeUuid (uuid : ByteArray) : String :=
  "-".intercalate ([ (0, 4), (4, 6), (6, 8), (8, 10), (10, 16) ].map fun (first, stop) =>
    hexEncode (uuid.extract first stop))

/-- Keep the label as raw bytes, even when it is not valid UTF-8. -/
def Volume.fields (v : Volume) (path : String) : List ByteArray :=
  let clean := cleanLabel v.label.toList
  let label := if clean.isEmpty then []
    else [" LABEL=\"".toUTF8, ByteArray.mk clean.toArray, "\"".toUTF8]
  let uuid := if v.uuid.toList.any (· != 0) then [s!" UUID=\"{volumeUuid v.uuid}\"".toUTF8] else []
  [(path ++ ":").toUTF8] ++ label ++ uuid ++ [s!" TYPE=\"{v.kind}\"\n".toUTF8]

private def zeros (n : Nat) := ByteArray.mk (Array.replicate n 0)

private def extSample (compat incompat readOnly : UInt8) : ByteArray :=
  zeros 1080 ++ ByteArray.mk #[0x53, 0xef] ++ zeros 34 ++
    ByteArray.mk #[compat, 0, 0, 0, incompat, 0, 0, 0, readOnly] ++ zeros (1536 - 1125)

#guard (probe? ("XFSB".toUTF8 ++ zeros 507)).isNone
#guard (probe? ((extSample 4 0 0).extract 0 1535)).isNone
#guard (probe? (zeros 1536)).isNone
#guard (probe? (extSample 0 0 0)).map (·.fields "disk") ==
  some ["disk:".toUTF8, " TYPE=\"ext2\"\n".toUTF8]
#guard (probe? (extSample 4 0 0)).map (·.kind) == some "ext3"
#guard (probe? (extSample 4 64 0)).map (·.kind) == some "ext4"
#guard (probe? (extSample 4 0 8)).map (·.kind) == some "ext4"
#guard (let xfs := "XFSB".toUTF8 ++ zeros 28 ++ "0123456789abcdef".toUTF8 ++ zeros 60 ++
          ByteArray.mk #[32, 255, 9, 0, 65] ++ zeros (512 - 113)
        (probe? xfs).map (·.fields "disk") == some [
          "disk:".toUTF8, " LABEL=\"".toUTF8, ByteArray.mk #[32, 255], "\"".toUTF8,
          " UUID=\"30313233-3435-3637-3839-616263646566\"".toUTF8, " TYPE=\"xfs\"\n".toUTF8])

private def inspectImage (path : String) : IO Unit := do
  let info ← (System.FilePath.mk path).symlinkMetadata
  unless info.type == .file do throw (IO.userError "expected a regular disk image")
  let file ← IO.FS.Handle.mk path .read
  let some volume := probe? (← file.read 2048) | return
  let out ← IO.getStdout
  for field in volume.fields path do out.write field
  out.flush

end Blkid

def runBlkid : Applet := TextApplet.run "blkid IMAGE..." fun args => do
  let opts ← TextApplet.parse args [] []
  if opts.operands.isEmpty then throw (IO.userError "expected at least one image")
  let mut code := exitOk
  for path in opts.operands do
    try Blkid.inspectImage path
    catch e =>
      if isBrokenPipe e then throw e
      reportFileError "blkid" path e
      code := exitFail
  return code

abbrev BlkidApplet := AppletTag "blkid" runBlkid

end Lutils
