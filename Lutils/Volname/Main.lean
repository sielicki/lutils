-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Posix

namespace Lutils

def runVolname : Applet := Posix.command "volname [DEVICE]" fun args => do
  let path ← match args with
    | [] => pure "/dev/cdrom"
    | [file] => pure file
    | _ => Posix.invalid "expected at most one device"
  let handle ← IO.FS.Handle.mk path .read
  -- The primary volume descriptor starts at 16 sectors of 2048 bytes.
  -- Its identifier occupies bytes 40 through 71. Never read the whole image.
  let mut bytes := ByteArray.empty
  while bytes.size < 32840 do
    let chunk ← handle.read (32840 - bytes.size).toUSize
    if chunk.isEmpty then Posix.invalid "truncated volume identifier"
    bytes := bytes ++ chunk
  let label := (bytes.extract 32808 32840).toList.takeWhile (· != 0)
  let padding := List.replicate (32 - label.length) (32 : UInt8)
  writeStdout ((ByteArray.mk (padding ++ label).toArray).push 10)

abbrev VolnameApplet := AppletTag "volname" runVolname

end Lutils
