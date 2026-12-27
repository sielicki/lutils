-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

-- udev escapes unsafe bytes in the by-label directory, e.g. a space is \x20.
private def diskLabel (value : String) : String := Id.run do
  let mut result := ""
  for b in value.toUTF8 do
    let c := Char.ofNat b.toNat
    if c.isAlphanum || "#+-.:=@_".contains c then
      result := result.push c
    else
      result := result ++ "\\x" ++ hexEncode (ByteArray.mk #[b])
  return result

private def diskAlias (uuid : Bool) (value : String) : IO (Option String) := do
  let folder := if uuid then "/dev/disk/by-uuid" else "/dev/disk/by-label"
  let .ok names ← (Linux.entries folder).toBaseIO | return none
  let key := if uuid then value.toLower else diskLabel value
  for name in names do
    if (if uuid then name.toLower else name) == key then
      let .ok path ← (IO.FS.realPath (folder ++ "/" ++ name)).toBaseIO | continue
      return some path.toString
  return none

def runFindfs : Applet := Linux.linuxApplet "findfs LABEL=label|UUID=uuid|/dev/DEVICE" fun args => do
  let [spec] := args | Linux.usageError
  if spec.startsWith "/dev/" then
    IO.println spec
    return exitOk
  let uuid := spec.startsWith "UUID="
  unless uuid || spec.startsWith "LABEL=" do Linux.usageError
  let some path ← diskAlias uuid (spec.drop (if uuid then 5 else 6)).copy | return exitFail
  IO.println path
  return exitOk

abbrev FindfsApplet := AppletTag "findfs" runFindfs

end Lutils
