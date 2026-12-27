-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

@[extern "lu_find_listing"] private opaque deviceFields (path : @& String)
    (follow : Bool) : IO (Array String)

private def matchingBlockDevice (path devno : String) : IO Bool := do
  let .ok info ← (deviceFields path false).toBaseIO | return false
  let some mode := info[2]? | return false
  unless mode.startsWith "b" do return false
  let some numbers := info[6]? | return false
  let parts := (numbers.splitOn ",").map fun s => s.trimAscii.copy
  return ":".intercalate parts == devno

-- Multiple block nodes can refer to the same device. Preserve directory
-- order so we choose the first visible node, which may differ from sysfs.
private partial def rootDevice (dir : System.FilePath) (devno : String) : IO (Option String) := do
  let .ok nodes ← dir.readDir.toBaseIO | return none
  for node in nodes do
    let path := node.path.toString
    if path.utf8ByteSize >= 256 then continue
    let .ok info ← node.path.symlinkMetadata.toBaseIO | continue
    if info.type == .dir then
      if let some found ← rootDevice node.path devno then return some found
    else if info.type == .other then
      if ← matchingBlockDevice path devno then return some path
  return none

def runRdev : Applet := linuxApplet "rdev" fun args => do
  unless args.isEmpty do usageError
  let .ok mounts ← (rows "/proc/self/mountinfo").toBaseIO | return exitFail
  for line in mounts.reverse do
    let _ :: _ :: devno :: _ :: "/" :: _ := wordsOf line | continue
    let some path ← rootDevice "/dev" devno | return exitFail
    IO.println (path ++ " /")
    return exitOk
  return exitFail

abbrev RdevApplet := AppletTag "rdev" runRdev

end Lutils
