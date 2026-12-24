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
  if fake.isEmpty then mountOp "umount" path

/-- Multicall registration for `umount`. -/
abbrev UmountApplet := AppletTag "umount" runUmount

end Lutils
