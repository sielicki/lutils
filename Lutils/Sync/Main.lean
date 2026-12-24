/- sync utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runSync : Applet := command "sync [FILE...]" fun args => do
  if args.isEmpty then syncAll
  else forPaths args syncFile

/-- Multicall registration for `sync`. -/
abbrev SyncApplet := AppletTag "sync" runSync

end Lutils
