import Lutils.Shared.Common

namespace Lutils


/-- Create missing entries only. The runtime has no timestamp-only update. -/
def runTouch : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "touch [-c] FILE..." args then return code
  let (before, positional) := splitDoubleDash args
  let noCreate := before.contains "-c" || before.contains "--no-create"
  let mut files := []
  for arg in before do
    if arg == "-c" || arg == "--no-create" then continue
    if arg.startsWith "-" then
      reportError prog s!"unsupported option '{arg}'"
      return exitFail
    files := arg :: files
  if files.isEmpty && positional.isEmpty then
    reportError prog "missing operand"
    return exitFail
  let mut code := exitOk
  for file in files.reverse ++ positional do
    let path : System.FilePath := file
    try
      if noCreate then
        match ← path.symlinkMetadata.toBaseIO with
        | .error (.noFileOrDirectory ..) => continue
        | .error e => throw e
        | .ok _ => throw (IO.userError "updating existing timestamps is unsupported")
      else discard <| IO.FS.Handle.mk path .writeNew
    catch e =>
      if let .alreadyExists .. := e then
        reportError prog s!"{file}: updating existing timestamps is unsupported"
      else reportFileError prog file e
      code := exitFail
  return code

/-- Multicall registration for `touch`. -/
abbrev TouchApplet := AppletTag "touch" runTouch

end Lutils
