/- umount utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runUmount : Applet := command "umount MOUNTPOINT" fun args => do
  let [path] := args | invalid "expected one mountpoint"
  if path.startsWith "-" then invalid "unsupported option"
  mountOp "umount" path

/-- Multicall registration for `umount`. -/
abbrev UmountApplet := AppletTag "umount" runUmount

end Lutils
