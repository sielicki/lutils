-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.LinuxMount

namespace Lutils

open Linux

/-- `mountpoint [-q|--quiet] [-d|--fs-devno] PATH` checks a mount target.
Quiet mode suppresses messages but still prints the requested device number. -/
def runMountpoint : Applet := linuxApplet "mountpoint [-q|--quiet] [-d|--fs-devno] PATH" fun args => do
  let path :: options := args.reverse | usageError
  if path.startsWith "-" then usageError
  let mut silent := false
  let mut fsDevno := false
  for arg in options do
    match arg with
    | "-q" | "--quiet" => silent := true
    | "-d" | "--fs-devno" => fsDevno := true
    | "-qd" | "-dq" =>
        silent := true
        fsDevno := true
    | _ => usageError
  let .ok real ← (IO.FS.realPath path).toBaseIO | do
    unless silent do reportError "mountpoint" s!"{path}: cannot resolve path"
    return exitFail
  -- Search from the last entry in case several mounts share a target.
  for line in (← rows "/proc/self/mountinfo").reverse do
    let _ :: _ :: devno :: _ :: dir :: _ := wordsOf line | continue
    if mountName dir == toString real then
      if fsDevno then IO.println devno
      else if !silent then IO.println s!"{path} is a mountpoint"
      return exitOk
  unless silent do IO.println s!"{path} is not a mountpoint"
  return 32

abbrev MountpointApplet := AppletTag "mountpoint" runMountpoint

end Lutils
