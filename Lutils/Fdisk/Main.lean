-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

private def bytesPerKiB : Nat := 1024
private def sectorBytes : Nat := 512

namespace Mbr

private def tableOffset : Nat := 446
private def entryCount : Nat := 4
private def entryBytes : Nat := 16
private def signatureOffset := tableOffset + entryCount * entryBytes
private def signature : ByteArray := ⟨#[0x55, 0xaa]⟩

private def hasSignature (sector : ByteArray) : Bool :=
  sector.extract signatureOffset sectorBytes == signature

-- Offsets relative to the start of each primary partition entry.
private def typeOffset : Nat := 4
private def startLbaOffset : Nat := 8
private def sectorCountOffset : Nat := 12
private def unusedType : UInt8 := 0

private def littleEndian32? (sector : ByteArray) (offset : Nat) : Option Nat := do
  let a ← sector[offset]?
  let b ← sector[offset + 1]?
  let c ← sector[offset + 2]?
  let d ← sector[offset + 3]?
  return a.toNat ||| (b.toNat <<< 8) ||| (c.toNat <<< 16) ||| (d.toNat <<< 24)

private def partition? (sector : ByteArray) (index : Nat) : Option (UInt8 × Nat × Nat) := do
  let entry := tableOffset + index * entryBytes
  let kind ← sector[entry + typeOffset]?
  guard (kind != unusedType)
  let start ← littleEndian32? sector (entry + startLbaOffset)
  let size ← littleEndian32? sector (entry + sectorCountOffset)
  return (kind, start, size)

-- A fourth entry ends immediately before the two signature bytes.
#guard
  let sector := ByteArray.mk (Array.replicate 494 0) ++
    ByteArray.mk #[0, 0, 0, 0, 0x83, 0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 0x55, 0xaa]
  hasSignature sector && (partition? sector 0).isNone &&
    partition? sector 3 == some (0x83, 0x04030201, 0x08070605) &&
    (partition? (sector.extract 0 509) 3).isNone &&
    !hasSignature (sector.set! 511 0)

end Mbr

private def readFirstSector (path : String) : IO (Option ByteArray) := do
  try
    let input ← IO.FS.Handle.mk path .read
    let sector ← input.read sectorBytes.toUSize
    -- libfdisk reports EINVAL when the first sector is incomplete.
    if sector.size != sectorBytes then throw (IO.userError "Invalid argument")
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
        let blocks := md.byteSize.toNat / bytesPerKiB
        if multiple then IO.println s!"{path}: {blocks}" else IO.println blocks
  | "-l" :: args | "--list" :: args =>
      let (before, after) := splitDoubleDash args
      if before.any (·.startsWith "-") then usageError
      let files := before ++ after
      if files.isEmpty then
        for name in ← entries "/sys/block" do
          let sectors ← number (← textAt s!"/sys/block/{name}/size")
          IO.println s!"Disk /dev/{name}: {sectors * sectorBytes} bytes, {sectors} sectors"
      let mut status := exitOk
      for path in files do
        let some sector ← readFirstSector path | do
          status := exitFail
          continue
        unless Mbr.hasSignature sector do
          reportError "fdisk" s!"{path}: missing MBR signature"
          status := exitFail
          continue
        IO.println s!"Disk {path}"
        IO.println "PART START END SECTORS TYPE"
        for i in [:Mbr.entryCount] do
          let some (kind, start, size) := Mbr.partition? sector i | continue
          IO.println s!"{i + 1} {start} {start + size - 1} {size} {kind}"
      return status
  | _ => usageError
  return exitOk

abbrev FdiskApplet := AppletTag "fdisk" runFdisk

end Lutils
