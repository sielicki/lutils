import Lutils.Shared.Linux

namespace Lutils

open Linux

def runPmap : Applet := linuxApplet "pmap PID..." fun args => do
  if args.isEmpty then usageError
  for arg in args do
    let pid ← number arg
    let name ← textAt s!"/proc/{pid}/comm"
    let maps ← rows s!"/proc/{pid}/maps"
    IO.println s!"{pid}: {name}"
    for line in maps do IO.println line
  return exitOk

abbrev PmapApplet := AppletTag "pmap" runPmap

end Lutils
