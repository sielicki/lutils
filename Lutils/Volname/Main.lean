-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Posix

namespace Lutils

namespace Volname

-- ISO 9660 places the primary volume descriptor at logical sector 16.
-- The volume identifier occupies bytes 40 through 71 (zero-based) within it.
private def sectorBytes : Nat := 2048
private def primaryDescriptorSector : Nat := 16
private def identifierOffset : Nat := 40
private def identifierWidth : Nat := 32
private def identifierStart := primaryDescriptorSector * sectorBytes + identifierOffset
private def identifierEnd := identifierStart + identifierWidth

/-- Preserve spaces in the field. BusyBox right-justifies the bytes before
the first NUL if the label is shorter than the field. -/
private def identifierLine (bytes : ByteArray) : ByteArray :=
  let label := (bytes.extract identifierStart identifierEnd).toList.takeWhile (· != 0)
  let padding := List.replicate (identifierWidth - label.length) ' '.toNat.toUInt8
  (ByteArray.mk (padding ++ label).toArray).push '\n'.toNat.toUInt8

#guard identifierEnd == 32840
#guard
  let header := ByteArray.mk (Array.replicate 32808 0)
  let full := "0123456789abcdef0123456789abcdef".toUTF8
  identifierLine (header ++ full ++ "extra".toUTF8) == full.push 10 &&
    identifierLine (header ++ "VOL\x00".toUTF8 ++ full) ==
      ByteArray.mk (Array.replicate 29 32) ++ "VOL\n".toUTF8

end Volname

def runVolname : Applet := Posix.command "volname [DEVICE]" fun args => do
  let path ← match args with
    | [] => pure "/dev/cdrom"
    | [file] => pure file
    | _ => Posix.invalid "expected at most one device"
  let handle ← IO.FS.Handle.mk path .read
  -- Stop at the end of the identifier, even for a full disc image.
  let mut bytes := ByteArray.empty
  while bytes.size < Volname.identifierEnd do
    let chunk ← handle.read (Volname.identifierEnd - bytes.size).toUSize
    if chunk.isEmpty then Posix.invalid "truncated volume identifier"
    bytes := bytes ++ chunk
  writeStdout (Volname.identifierLine bytes)

abbrev VolnameApplet := AppletTag "volname" runVolname

end Lutils
