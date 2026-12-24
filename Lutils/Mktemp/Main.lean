import Lutils.Shared.Common

namespace Lutils


/-- Use the runtime's atomic private temporary file and directory creation. -/
def runMktemp : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "mktemp [-d]" args then return code
  try
    match args with
    | [] =>
        let (_, path) ← IO.FS.createTempFile
        IO.println path
    | ["-d"] | ["--directory"] => IO.println (← IO.FS.createTempDir)
    | _ =>
        reportError prog "only default temporary names with optional -d are supported"
        return exitFail
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Multicall registration for `mktemp`. -/
abbrev MktempApplet := AppletTag "mktemp" runMktemp

end Lutils
