import Lutils.Shared.Linux

namespace Lutils

open Linux

/-- `lsblk [-b] [-n|--noheadings] [DEVICE...]` lists partitions in KiB or bytes (-b).
    Use -n or --noheadings to omit the column names. -/
def runLsblk : Applet := linuxApplet "lsblk [-b] [-n|--noheadings] [DEVICE...]" fun args => do
  let mut bytes := false
  let mut headings := true
  let mut devices := #[]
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
      devices := devices.push (if arg.startsWith "/dev/" then (arg.drop 5).copy else arg)
  let names := devices.toList
  let mut missing := names
  if headings then
    IO.println (if bytes then "NAME MAJ:MIN SIZE_BYTES" else "NAME MAJ:MIN SIZE_KiB")
  for line in ← rows "/proc/partitions" do
    let [major, minor, blocks, name] := wordsOf line | continue
    if major == "major" || (!names.isEmpty && !names.contains name) then continue
    let size := (← number blocks) * (if bytes then 1024 else 1)
    IO.println s!"{name} {major}:{minor} {size}"
    missing := missing.filter (· != name)
  for name in missing do IO.eprintln s!"lsblk: {name}: not a block device"
  return if missing.isEmpty then exitOk else exitFail

abbrev LsblkApplet := AppletTag "lsblk" runLsblk

end Lutils
