import Lutils.Shared.Linux
import Lutils.Shared.LinuxMount

namespace Lutils

open Linux

/-- List mounts in kernel order, optionally filtering by a comma-separated list of filesystem types. -/
def runMount : Applet := linuxApplet "mount [-t|--types TYPE[,TYPE...]]" fun args => do
  let fsTypes ← match args with
    | [] => pure []
    | ["-t", names] | ["--types", names] => pure (names.splitOn ",")
    | _ => usageError
  for line in ← rows "/proc/self/mounts" do
    let src :: target :: kind :: opts :: _ := wordsOf line | continue
    if !fsTypes.isEmpty && !fsTypes.contains kind then continue
    IO.println s!"{mountName src} on {mountName target} type {kind} ({opts})"
  return exitOk

abbrev MountApplet := AppletTag "mount" runMount

end Lutils
