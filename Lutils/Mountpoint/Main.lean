import Lutils.Shared.Linux
import Lutils.Shared.LinuxMount

namespace Lutils

open Linux

def runMountpoint : Applet := linuxApplet "mountpoint [-q] PATH" fun args => do
  let (silent, path) ← match args with
    | ["-q", path] | ["--quiet", path] => pure (true, path)
    | [path] => pure (false, path)
    | _ => usageError
  if path.startsWith "-" then usageError
  let .ok real ← (IO.FS.realPath path).toBaseIO | do
    unless silent do reportError "mountpoint" s!"{path}: cannot resolve path"
    return exitFail
  for line in ← rows "/proc/self/mountinfo" do
    if let some dir := (wordsOf line)[4]? then
      if mountName dir == toString real then
        unless silent do IO.println s!"{path} is a mountpoint"
        return exitOk
  unless silent do IO.println s!"{path} is not a mountpoint"
  return 32

abbrev MountpointApplet := AppletTag "mountpoint" runMountpoint

end Lutils
