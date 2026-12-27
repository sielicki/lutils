-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

@[extern "lu_find_listing"] private opaque deviceFields (path : @& String)
    (follow : Bool) : IO (Array String)

private def rootDevice (devno : String) : IO (Option String) := do
  let .ok fields ← (rows s!"/sys/dev/block/{devno}/uevent").toBaseIO | return none
  let some field := fields.find? (·.startsWith "DEVNAME=") | return none
  let path := "/dev/" ++ (field.drop 8).copy
  -- A container may expose the host's sysfs and a different /dev.
  -- Check the block type and the major/minor pair without following links.
  let .ok info ← (deviceFields path false).toBaseIO | return none
  let some mode := info[2]? | return none
  unless mode.startsWith "b" do return none
  let some numbers := info[6]? | return none
  let parts := (numbers.splitOn ",").map fun s => s.trimAscii.copy
  if ":".intercalate parts != devno then return none
  return some path

def runRdev : Applet := linuxApplet "rdev" fun args => do
  unless args.isEmpty do usageError
  let .ok mounts ← (rows "/proc/self/mountinfo").toBaseIO | return exitFail
  for line in mounts.reverse do
    let _ :: _ :: devno :: _ :: "/" :: _ := wordsOf line | continue
    let some path ← rootDevice devno | return exitFail
    IO.println (path ++ " /")
    return exitOk
  return exitFail

abbrev RdevApplet := AppletTag "rdev" runRdev

end Lutils
