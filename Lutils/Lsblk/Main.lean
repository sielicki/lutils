import Lutils.Shared.Linux

namespace Lutils

open Linux

def runLsblk : Applet := linuxApplet "lsblk [-b] [DEVICE...]" fun args => do
  let bytes := args.head? == some "-b"
  let paths := if bytes then args.tail else args
  if paths.any (·.startsWith "-") then usageError
  let names := paths.map fun path =>
    if path.startsWith "/dev/" then (path.drop 5).copy else path
  let mut missing := names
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
