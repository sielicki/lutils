import Lutils.Shared.Posix

namespace Lutils

open Posix

/-- `fsfreeze (-f|--freeze|-u|--unfreeze) [--] MOUNTPOINT` freezes or thaws one filesystem. -/
def runFsfreeze : Applet := command "fsfreeze (-f|--freeze|-u|--unfreeze) [--] MOUNTPOINT" fun args => do
  let (before, after) := splitDoubleDash args
  let mut freeze := false
  let mut thaw := false
  let mut paths := after
  for arg in before do
    match arg with
    | "-f" | "--freeze" => freeze := true
    | "-u" | "--unfreeze" => thaw := true
    | _ =>
        if arg.startsWith "-" && arg != "-" then invalid s!"unsupported option '{arg}'"
        paths := arg :: paths
  if freeze && thaw then invalid "--freeze and --unfreeze are mutually exclusive"
  unless freeze || thaw do invalid "expected --freeze or --unfreeze"
  let [path] := paths | invalid "expected one mountpoint"
  try mountOp (if freeze then "freeze" else "thaw") path
  catch e => invalid s!"{path}: {describeError e}"

/-- Multicall registration for `fsfreeze`. -/
abbrev FsfreezeApplet := AppletTag "fsfreeze" runFsfreeze

end Lutils
