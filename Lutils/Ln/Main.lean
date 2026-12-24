import Lutils.Shared.Link
import Lutils.Shared.Path

namespace Lutils


open System (FilePath)

/-- Hard links, without implicit replacement of existing entries. -/
def runLn : Applet := fun prog args => do
  match ← linkOperands prog "ln TARGET [LINK_NAME]" args with
  | .error code => return code
  | .ok files =>
      let (src, dest) ← match files with
        | [source] => pure (source, ".")
        | [source, dest] => pure (source, dest)
        | _ => return ← linkUsageError prog "expected one or two operands"
      let target : FilePath := dest
      let path := if ← target.isDir then target / baseNameOf src else target
      try
        IO.FS.hardLink src path
        return exitOk
      catch e =>
        reportFileError prog path.toString e
        return exitFail

/-- Multicall registration for `ln`. -/
abbrev LnApplet := AppletTag "ln" runLn

end Lutils
