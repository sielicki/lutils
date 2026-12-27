-- SPDX-License-Identifier: Apache-2.0
/- Usage: umount [--fake] [--] MOUNTPOINT
   --fake validates the arguments and skips the unmount system call. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runUmount : Applet := command "umount [--fake] [--] MOUNTPOINT" fun args => do
  let (before, after) := splitDoubleDash args
  let (fake, paths) := before.partition (· == "--fake")
  if paths.any (·.startsWith "-") then invalid "unsupported option"
  let [path] := paths ++ after | invalid "expected one mountpoint"
  if fake.isEmpty then
    try
      -- Linux can reject umount for lack of privilege before looking up the target.
      discard (System.FilePath.mk path).metadata
      mountOp "umount" path
    catch e =>
      invalid s!"{path}: {describeError e}"

/-- Standalone entry point for `umount`. -/
abbrev UmountApplet := AppletTag "umount" runUmount

end Lutils
