-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Posix

namespace Lutils
namespace Fsfreeze

@[extern "lu_fsfreeze"] private opaque setFrozen (path : @& String) (freeze : Bool) : IO Unit

def parse (args : List String) : Except String (Bool × String) := do
  let (before, after) := splitDoubleDash args
  let mut freeze := false
  let mut thaw := false
  let mut paths := after
  for arg in before do
    match arg with
    | "-f" | "--freeze" => freeze := true
    | "-u" | "--unfreeze" => thaw := true
    | _ =>
      if arg.startsWith "-" && arg != "-" then throw s!"unsupported option '{arg}'"
      paths := arg :: paths
    if freeze && thaw then throw "mutually exclusive arguments: --freeze --unfreeze"
  unless freeze || thaw do throw "neither --freeze or --unfreeze specified"
  match paths with
  | [] => throw "no filename specified"
  | [path] => return (freeze, path)
  | _ => throw "unexpected number of arguments\nTry 'fsfreeze --help' for more information."

#guard (parse ["-u", "--", "-f"]).toOption == some (false, "-f")
#guard (parse ["-f", "--freeze", "disk"]).toOption == some (true, "disk")
#guard parse ["-f", "-u", "--unknown"] = .error "mutually exclusive arguments: --freeze --unfreeze"

end Fsfreeze

/-- `fsfreeze (-f|--freeze|-u|--unfreeze) [--] MOUNTPOINT` freezes or thaws one filesystem. -/
def runFsfreeze : Applet := Posix.command "fsfreeze (-f|--freeze|-u|--unfreeze) [--] MOUNTPOINT" fun args => do
  let (freeze, path) ← IO.ofExcept (Fsfreeze.parse args)
  unless System.Platform.isLinux do Posix.invalid "requires Linux mount operations"
  try Fsfreeze.setFrozen path freeze
  catch e =>
    match e with
    | .otherError _ message =>
      let action := if freeze then "freeze" else "unfreeze"
      Posix.invalid s!"{path}: {action} failed: {message}"
    | _ => Posix.invalid s!"cannot open {path}: {describeError e}"

/-- Standalone entry point for `fsfreeze`. -/
abbrev FsfreezeApplet := AppletTag "fsfreeze" runFsfreeze

end Lutils
