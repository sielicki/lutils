/- fsfreeze utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runFsfreeze : Applet := command "fsfreeze --freeze|--unfreeze MOUNTPOINT" fun args => do
  match args with
  | ["--freeze", path] | ["-f", path] => mountOp "freeze" path
  | ["--unfreeze", path] | ["-u", path] => mountOp "thaw" path
  | _ => invalid "expected --freeze or --unfreeze and a directory"

/-- Multicall registration for `fsfreeze`. -/
abbrev FsfreezeApplet := AppletTag "fsfreeze" runFsfreeze

end Lutils
