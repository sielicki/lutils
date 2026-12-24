import Lutils.Shared.Linux
import Lutils.Shared.LinuxMatch

namespace Lutils

open Linux

def runPidof : Applet := linuxApplet "pidof [-s] NAME..." fun args => do
  let single := args.head? == some "-s"
  let names := if single then args.tail else args
  if names.isEmpty || names.any (·.startsWith "-") then usageError
  let matchesFound ← matchingNames names
  if matchesFound.isEmpty then return exitFail
  let ids := matchesFound.reverse.map (fun row => toString row.pid)
  IO.println (" ".intercalate (if single then ids.take 1 else ids))
  return exitOk

abbrev PidofApplet := AppletTag "pidof" runPidof

end Lutils
