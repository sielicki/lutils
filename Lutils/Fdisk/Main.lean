-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

private def partitionWord (sector : ByteArray) (offset : Nat) : Nat :=
  sector[offset]!.toNat + 256 * sector[offset+1]!.toNat +
    65536 * sector[offset+2]!.toNat + 16777216 * sector[offset+3]!.toNat

private def readFirstSector (path : String) : IO (Option ByteArray) := do
  try
    let input ← IO.FS.Handle.mk path .read
    let sector ← input.read 512
    -- libfdisk reports EINVAL when the first sector is incomplete.
    if sector.size != 512 then throw (IO.userError "Invalid argument")
    return some sector
  catch e =>
    let reason := match e with
      | .inappropriateType _ Errno.enotdir _ => "Not a directory"
      | .inappropriateType _ Errno.eisdir _ => "Is a directory"
      | _ => describeError e
    reportError "fdisk" s!"cannot open {path}: {reason}"
    return none

/-- List disks or primary MBR entries with `-l` / `--list`, or report whole KiB for
regular images with `-s` / `--getsz`. Both operations are read-only. -/
def runFdisk : Applet := linuxApplet
    "fdisk (-l|--list) [IMAGE...] | fdisk (-s|--getsz) IMAGE..." fun args => do
  match args with
  | "-s" :: args | "--getsz" :: args =>
      let (before, after) := splitDoubleDash args
      let files := before ++ after
      if files.isEmpty || before.any (·.startsWith "-") then usageError
      let multiple := files.length != 1
      for path in files do
        let md ← (System.FilePath.mk path).metadata
        unless md.type == .file do
          throw (IO.userError s!"{path}: expected a regular image file")
        -- util-linux fdisk divides the 512-byte sector count by two.
        let blocks := md.byteSize.toNat / 1024
        if multiple then IO.println s!"{path}: {blocks}" else IO.println blocks
  | "-l" :: args | "--list" :: args =>
      let (before, after) := splitDoubleDash args
      if before.any (·.startsWith "-") then usageError
      let files := before ++ after
      if files.isEmpty then
        for name in ← entries "/sys/block" do
          let sectors ← number (← textAt s!"/sys/block/{name}/size")
          IO.println s!"Disk /dev/{name}: {sectors * 512} bytes, {sectors} sectors"
      let mut status := exitOk
      for path in files do
        let some sector ← readFirstSector path | do
          status := exitFail
          continue
        unless sector[510]! == 85 && sector[511]! == 170 do
          reportError "fdisk" s!"{path}: missing MBR signature"
          status := exitFail
          continue
        IO.println s!"Disk {path}"
        IO.println "PART START END SECTORS TYPE"
        for i in [:4] do
          let entry := 446 + i * 16
          let kind := sector[entry+4]!
          if kind == 0 then continue
          let start := partitionWord sector (entry + 8)
          let size := partitionWord sector (entry + 12)
          IO.println s!"{i + 1} {start} {start + size - 1} {size} {kind}"
      return status
  | _ => usageError
  return exitOk

abbrev FdiskApplet := AppletTag "fdisk" runFdisk

end Lutils
