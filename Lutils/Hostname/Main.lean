import Lutils.Shared.Linux

namespace Lutils

open Linux

def runHostname : Applet := linuxApplet "hostname [-s|-d]" fun args => do
  let name ← kernelValue "hostname"
  match args with
  | [] => IO.println name
  | ["-s"] | ["--short"] => IO.println ((name.splitOn ".").headD name)
  | ["-d"] | ["--domain"] => IO.println (".".intercalate (name.splitOn ".").tail)
  | _ => usageError
  return exitOk

abbrev HostnameApplet := AppletTag "hostname" runHostname

end Lutils
