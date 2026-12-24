import Lutils.Shared.Linux
import Lutils.Shared.LinuxLoad

namespace Lutils

open Linux

def runUptime : Applet := linuxApplet "uptime [-p|--raw]" fun args => do
  match args with
  | [] => IO.println (← uptimeSummary)
  | ["--raw"] => IO.println (← uptimeSeconds)
  | ["-p"] | ["--pretty"] => IO.println (elapsedText (← uptimeSeconds))
  | _ => usageError
  return exitOk

abbrev UptimeApplet := AppletTag "uptime" runUptime

end Lutils
