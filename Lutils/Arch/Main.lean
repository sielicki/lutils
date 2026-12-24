import Lutils.Shared.Linux

namespace Lutils

open Linux

def runArch : Applet := linuxApplet "arch" fun args => do
  unless args.isEmpty do usageError
  IO.println architecture
  return exitOk

abbrev ArchApplet := AppletTag "arch" runArch

end Lutils
