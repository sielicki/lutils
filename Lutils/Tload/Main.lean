import Lutils.Shared.Linux
import Lutils.Shared.LinuxLoad

namespace Lutils

open Linux

def runTload : Applet := linuxApplet "tload" fun args => do
  unless args.isEmpty do usageError
  for (minutes, avg) in [1, 5, 15].zip (← loads) do
    let full ← number ((avg.splitOn ".").headD "")
    let bar := String.ofList (List.replicate (min full 70) '#')
    IO.println s!"{minutes}m {avg} {bar}"
  return exitOk

abbrev TloadApplet := AppletTag "tload" runTload

end Lutils
