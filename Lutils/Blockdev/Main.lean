/- Usage: blockdev --getsize64|--getsz|--getss|--getro DEVICE...
   --getsz reports the size in 512-byte sectors regardless of the logical sector size. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runBlockdev : Applet := command "blockdev --getsize64|--getsz|--getss|--getro DEVICE..." fun args => do
  let query :: devices := args | invalid "missing query"
  if !["--getsize64", "--getsz", "--getss", "--getro"].contains query then invalid "unsupported query"
  forPaths devices fun path => do
    if query == "--getsz" then
      let some bytes := (← deviceQuery "--getsize64" path).toNat? | invalid "invalid device size"
      IO.println (bytes / 512)
    else
      IO.println (← deviceQuery query path)

/-- Multicall registration for `blockdev`. -/
abbrev BlockdevApplet := AppletTag "blockdev" runBlockdev

end Lutils
