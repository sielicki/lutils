-- SPDX-License-Identifier: Apache-2.0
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
    if freeze && thaw then invalid "mutually exclusive arguments: --freeze --unfreeze"
  unless freeze || thaw do invalid "neither --freeze or --unfreeze specified"
  match paths with
  | [] => invalid "no filename specified"
  | [path] => mountOp (if freeze then "freeze" else "thaw") path
  | _ => invalid "unexpected number of arguments\nTry 'fsfreeze --help' for more information."

/-- Standalone entry point for `fsfreeze`. -/
abbrev FsfreezeApplet := AppletTag "fsfreeze" runFsfreeze

end Lutils
