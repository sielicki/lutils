/- blockdev utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runBlockdev : Applet := command "blockdev --getsize64|--getss|--getro DEVICE..." fun args => do
  let query :: devices := args | invalid "missing query"
  if !["--getsize64", "--getss", "--getro"].contains query then invalid "unsupported query"
  forPaths devices fun path => do IO.println (← deviceQuery query path)

/-- Multicall registration for `blockdev`. -/
abbrev BlockdevApplet := AppletTag "blockdev" runBlockdev

end Lutils
