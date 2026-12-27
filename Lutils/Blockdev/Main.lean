-- SPDX-License-Identifier: Apache-2.0
/- Usage: blockdev --getsize64|--getsz|--getss|--getro DEVICE...
   --getsz reports the size in 512-byte sectors regardless of the logical sector size. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runBlockdev : Applet := command "blockdev --getsize64|--getsz|--getss|--getro DEVICE..." fun args => do
  let query :: devices := args | invalid "not enough arguments\nTry 'blockdev --help' for more information."
  if !["--getsize64", "--getsz", "--getss", "--getro"].contains query then invalid "unsupported query"
  let (before, after) := splitDoubleDash devices
  if before.any (fun p => p.startsWith "-" && p != "-") then invalid "unsupported option"
  if before.isEmpty && after.isEmpty then
    invalid "no device specified\nTry 'blockdev --help' for more information."
  for path in before ++ after do
    IO.println (← deviceQuery query path)

/-- Standalone entry point for `blockdev`. -/
abbrev BlockdevApplet := AppletTag "blockdev" runBlockdev

end Lutils
