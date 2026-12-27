-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

/-- `hostname [-s|--short|-d|--domain|-y|--yp|--nis]` displays the kernel hostname,
its first label or suffix, or the separate NIS domain. No DNS lookups or writes. -/
def runHostname : Applet := linuxApplet "hostname [-s|--short|-d|--domain|-y|--yp|--nis]" fun args => do
  match args with
  | [] => IO.println (← kernelValue "hostname")
  | ["-s"] | ["--short"] =>
      let name ← kernelValue "hostname"
      IO.println ((name.splitOn ".").headD name)
  | ["-d"] | ["--domain"] =>
      let name ← kernelValue "hostname"
      IO.println (".".intercalate (name.splitOn ".").tail)
  | ["-y"] | ["--yp"] | ["--nis"] => IO.println (← kernelValue "domainname")
  | _ => usageError
  return exitOk

abbrev HostnameApplet := AppletTag "hostname" runHostname

end Lutils
