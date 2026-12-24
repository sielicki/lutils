/- chroot utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runChroot : Applet := command "chroot NEWROOT COMMAND..." fun args => do
  let dir :: cmd := args | invalid "expected a root directory and command"
  if dir.startsWith "-" then invalid "unsupported option"
  launch "chroot" dir cmd

/-- Multicall registration for `chroot`. -/
abbrev ChrootApplet := AppletTag "chroot" runChroot

end Lutils
