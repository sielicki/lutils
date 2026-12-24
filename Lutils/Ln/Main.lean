import Lutils.Shared.Link
import Lutils.Shared.Path

namespace Lutils

open System (FilePath)

@[extern "lu_symlink"] private opaque makeSymlink (target path : @& String) : IO Unit

/-- Preserve the target text verbatim, including relative or missing paths. -/
def runLn : Applet := fun prog args => do
  let (before, rest) := args.span (· != "--")
  let symbolic := fun (arg : String) => arg == "-s" || arg == "--symbolic"
  let operands := before.filter (fun arg => !symbolic arg) ++ rest
  match ← linkOperands prog "ln [-s|--symbolic] TARGET [LINK_NAME]" operands with
  | .error code => return code
  | .ok files =>
      let (src, dest) ← match files with
        | [source] => pure (source, ".")
        | [source, dest] => pure (source, dest)
        | _ => return ← linkUsageError prog "expected one or two operands"
      let target : FilePath := dest
      let path := if ← target.isDir then target / baseNameOf src else target
      try
        if before.any symbolic then makeSymlink src path.toString
        else IO.FS.hardLink src path
        return exitOk
      catch e =>
        reportFileError prog path.toString e
        return exitFail

/-- Multicall registration for `ln`. -/
abbrev LnApplet := AppletTag "ln" runLn

end Lutils
