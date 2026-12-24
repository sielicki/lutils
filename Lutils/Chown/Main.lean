/- chown utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runChown : Applet := command "chown OWNER[:GROUP] FILE..." fun args => do
  let spec :: paths := args | invalid "missing owner"
  let (owner, group) ← match spec.splitOn ":" with
    | [name] => pure (name, "")
    | [name, grp] =>
        if grp.isEmpty then invalid "expected a group after ':'"
        pure (name, grp)
    | _ => invalid "invalid owner"
  if owner.isEmpty && group.isEmpty then invalid "missing owner"
  forPaths paths fun path => setOwner path owner group

/-- Multicall registration for `chown`. -/
abbrev ChownApplet := AppletTag "chown" runChown

end Lutils
