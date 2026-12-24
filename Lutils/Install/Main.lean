import Lutils.Shared.Common
import Lutils.Shared.Path

namespace Lutils

open System (FilePath)

@[extern "lu_install_new"] private opaque copyInstallNew (src dest : @& String) : IO Unit

private def installNew (src dest : FilePath) : IO Unit := do
  unless (← src.metadata).type == .file do throw (IO.userError "expected a regular file")
  let target := if ← dest.isDir then dest / baseNameOf src.toString else dest
  copyInstallNew src.toString target.toString

def runInstall : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "install SOURCE DEST | install -d DIRECTORY..." args then return code
  try
    match args with
    | "-d" :: dirs =>
        if dirs.isEmpty then throw (IO.userError "missing directory")
        for dir in dirs do
          if dir.startsWith "-" then throw (IO.userError s!"unsupported option '{dir}'")
        for dir in dirs do IO.FS.createDirAll dir
    | [src, dest] =>
        if src.startsWith "-" || dest.startsWith "-" then throw (IO.userError "unsupported option")
        installNew src dest
    | _ => throw (IO.userError "expected SOURCE DEST or -d DIRECTORY...")
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Multicall registration for `install`. -/
abbrev InstallApplet := AppletTag "install" runInstall

end Lutils
