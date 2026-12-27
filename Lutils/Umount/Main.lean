-- SPDX-License-Identifier: Apache-2.0
/- Usage: umount [--fake] [--] MOUNTPOINT
   --fake validates the arguments and skips the unmount system call. -/
import Lutils.Shared.Posix

namespace Lutils
namespace Umount

@[extern "lu_umount"] private opaque unmount (path : @& String) : IO Unit

def parse (args : List String) : Except String (Option String) := do
  let (before, after) := splitDoubleDash args
  let (fake, paths) := before.partition (· == "--fake")
  if paths.any (·.startsWith "-") then throw "unsupported option"
  let [path] := paths ++ after | throw "expected one mountpoint"
  return if fake.isEmpty then some path else none

#guard (parse ["--fake", "mount"]).toOption == some none
#guard (parse ["--", "--fake"]).toOption == some (some "--fake")
#guard (parse ["--fake"]).toOption.isNone

end Umount

def runUmount : Applet := Posix.command "umount [--fake] [--] MOUNTPOINT" fun args => do
  if let some path ← IO.ofExcept (Umount.parse args) then
    try
      -- Linux can reject umount for lack of privilege before looking up the target.
      discard (System.FilePath.mk path).metadata
      unless System.Platform.isLinux do Posix.invalid "requires Linux mount operations"
      Umount.unmount path
    catch e =>
      Posix.invalid s!"{path}: {describeError e}"

/-- Standalone entry point for `umount`. -/
abbrev UmountApplet := AppletTag "umount" runUmount

end Lutils
