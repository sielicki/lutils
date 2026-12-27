-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

private def volumeUuid (uuid : ByteArray) : String :=
  "-".intercalate ([ (0, 4), (4, 6), (6, 8), (8, 10), (10, 16) ].map fun (first, stop) =>
    hexEncode (uuid.extract first stop))

private def printVolume (path kind : String) (label uuid : ByteArray) : IO Unit := do
  let raw := label.toList.takeWhile (· != 0)
  let clean := (raw.reverse.dropWhile (fun b => isAsciiSpace (Char.ofNat b.toNat))).reverse
  let out ← IO.getStdout
  out.putStr (path ++ ":")
  unless clean.isEmpty do
    out.putStr " LABEL=\""
    out.write (ByteArray.mk clean.toArray)
    out.putStr "\""
  if uuid.toList.any (· != 0) then out.putStr s!" UUID=\"{volumeUuid uuid}\""
  out.putStr s!" TYPE=\"{kind}\"\n"
  out.flush

private def inspectImage (path : String) : IO Unit := do
  let info ← (System.FilePath.mk path).symlinkMetadata
  unless info.type == .file do throw (IO.userError "expected a regular disk image")
  let file ← IO.FS.Handle.mk path .read
  let data ← file.read 2048
  if data.size >= 512 && data.extract 0 4 == "XFSB".toUTF8 then
    printVolume path "xfs" (data.extract 108 120) (data.extract 32 48)
    return
  -- The ext superblock starts at byte 1024. Inspect the low byte of
  -- each little-endian feature word for extents, 64-bit or journal flags.
  if data.size < 1536 then return
  let sb := data.extract 1024 data.size
  if sb[56]! != 0x53 || sb[57]! != 0xef then return
  let kind :=
    if (sb[96]! &&& 0xc0) != 0 || (sb[100]! &&& 0x28) != 0 then "ext4"
    else if (sb[92]! &&& 4) != 0 then "ext3" else "ext2"
  printVolume path kind (sb.extract 120 136) (sb.extract 104 120)

def runBlkid : Applet := TextApplet.run "blkid IMAGE..." fun args => do
  let opts ← TextApplet.parse args [] []
  if opts.operands.isEmpty then throw (IO.userError "expected at least one image")
  let mut code := exitOk
  for path in opts.operands do
    try inspectImage path
    catch e =>
      if isBrokenPipe e then throw e
      reportFileError "blkid" path e
      code := exitFail
  return code

abbrev BlkidApplet := AppletTag "blkid" runBlkid

end Lutils
