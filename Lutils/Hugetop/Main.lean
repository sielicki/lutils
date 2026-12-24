import Lutils.Shared.Linux
import Lutils.Shared.LinuxMemory

namespace Lutils

open Linux

def runHugetop : Applet := linuxApplet "hugetop [-o]" fun args => do
  unless args.isEmpty || args == ["-o"] || args == ["--once"] do usageError
  let info ← memInfo
  for line in info do
    if line.contains "Huge" || line.startsWith "Hugetlb:" then IO.println line
  return exitOk

abbrev HugetopApplet := AppletTag "hugetop" runHugetop

end Lutils
