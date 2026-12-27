-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Posix

namespace Lutils

@[extern "lu_canonical_hostname"] private opaque canonicalHostname : IO String

def runDnsdomainname : Applet := Posix.command "dnsdomainname" fun args => do
  if !args.isEmpty then Posix.invalid "unexpected operand"
  let labels := (← canonicalHostname).splitOn "."
  if !labels.tail.isEmpty then IO.println (".".intercalate labels.tail)

abbrev DnsdomainnameApplet := AppletTag "dnsdomainname" runDnsdomainname

end Lutils
