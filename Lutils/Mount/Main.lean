import Lutils.Shared.Linux
import Lutils.Shared.LinuxMount

namespace Lutils

open Linux

def runMount : Applet := linuxApplet "mount [-t TYPE]" fun args => do
  let fsType ← match args with
    | [] => pure none
    | ["-t", name] | ["--types", name] => pure (some name)
    | _ => usageError
  for line in ← rows "/proc/self/mounts" do
    let src :: target :: kind :: opts :: _ := wordsOf line | continue
    if fsType.isSome && fsType != some kind then continue
    IO.println s!"{mountName src} on {mountName target} type {kind} ({opts})"
  return exitOk

abbrev MountApplet := AppletTag "mount" runMount

end Lutils
