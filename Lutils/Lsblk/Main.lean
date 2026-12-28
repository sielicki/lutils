-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.ByteUnits
import Lutils.Shared.Linux

namespace Lutils

open Linux

private def deviceName (arg : String) : String :=
  match arg.dropPrefix? "/dev/" with
  | some name => name.copy
  | none => arg

/-- The block count in /proc/partitions is always in KiB. -/
private def partitionSize (bytes : Bool) (blocks : String) : Except String Nat := do
  let kib ← parseNumber blocks
  return if bytes then kib * ByteUnits.bytesPerKiB else kib

-- util-linux distinguishes partial success from a complete lookup failure.
private def exitNoMatch : UInt32 := 32
private def exitPartialMatch : UInt32 := 64

private def lookupStatus (printed : Bool) (missing : Array (String × String)) : UInt32 :=
  if missing.isEmpty then exitOk else if printed then exitPartialMatch else exitNoMatch

#guard deviceName "/dev/sda" == "sda" && deviceName "sda" == "sda"
#guard (partitionSize true "3").toOption == some 3072 &&
  (partitionSize false "3").toOption == some 3 && (partitionSize true "bad").toOption.isNone
#guard
  let missing := #[("/dev/sda", "sda")]
  lookupStatus false #[] == 0 && lookupStatus false missing == 32 && lookupStatus true missing == 64

/-- `lsblk [-b] [-n|--noheadings] [DEVICE...]` lists partitions in KiB or bytes (-b).
    Use -n or --noheadings to omit the column names. -/
def runLsblk : Applet := linuxApplet "lsblk [-b] [-n|--noheadings] [DEVICE...]" fun args => do
  let mut bytes := false
  let mut headings := true
  let mut devices : Array (String × String) := #[]
  for arg in args do
    if arg == "--noheadings" then headings := false
    else if arg.startsWith "-" then
      if arg == "-" then usageError
      for c in arg.toList.tail do
        match c with
        | 'b' => bytes := true
        | 'n' => headings := false
        | _ => usageError
    else
      devices := devices.push (arg, deviceName arg)
  let mut missing := devices
  let mut printed := false
  for line in ← rows "/proc/partitions" do
    let [major, minor, blocks, name] := wordsOf line | continue
    if major == "major" || (!devices.isEmpty && !missing.any (·.2 == name)) then continue
    let size ← IO.ofExcept (partitionSize bytes blocks)
    if headings && !printed then
      IO.println (if bytes then "NAME MAJ:MIN SIZE_BYTES" else "NAME MAJ:MIN SIZE_KiB")
    IO.println s!"{name} {major}:{minor} {size}"
    printed := true
    missing := missing.filter (·.2 != name)
  -- util-linux 2.42 reports stat failures separately from non-block files.
  for (arg, _) in missing do
    let result ← (System.FilePath.mk arg).metadata.toBaseIO
    let reason := match result with
      | .ok _ => "not a block device"
      | .error e => describeLookupError e
    reportError "lsblk" s!"{arg}: {reason}"
  return lookupStatus printed missing

abbrev LsblkApplet := AppletTag "lsblk" runLsblk

end Lutils
