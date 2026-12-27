-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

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
      let name := if arg.startsWith "/dev/" then (arg.drop 5).copy else arg
      devices := devices.push (arg, name)
  let mut missing := devices
  let mut printed := false
  for line in ← rows "/proc/partitions" do
    let [major, minor, blocks, name] := wordsOf line | continue
    if major == "major" || (!devices.isEmpty && !missing.any (·.2 == name)) then continue
    let size := (← number blocks) * (if bytes then 1024 else 1)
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
      | .error (.inappropriateType _ 20 _) => "Not a directory"
      | .error (.invalidArgument _ 36 _) => "File name too long"
      | .error (.invalidArgument _ 40 _) => "Too many levels of symbolic links"
      | .error e => describeError e
    reportError "lsblk" s!"{arg}: {reason}"
  -- util-linux distinguishes a partial match (64) from no matches (32).
  return if missing.isEmpty then exitOk else if printed then 64 else 32

abbrev LsblkApplet := AppletTag "lsblk" runLsblk

end Lutils
