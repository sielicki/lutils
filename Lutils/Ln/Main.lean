import Lutils.Shared.Link
import Lutils.Shared.Path

namespace Lutils

open System (FilePath)

@[extern "lu_symlink"] private opaque makeSymlink (target path : @& String) : IO Unit

private def expandLnOptions (arg : String) : List String :=
  if arg.startsWith "-" && !arg.startsWith "--" && arg.length > 2 &&
      (arg.toList.drop 1).all (fun c => c == 's' || c == 'T') then
    (arg.toList.drop 1).map (fun c => "-" ++ String.singleton c)
  else [arg]

/-- Preserve the target text verbatim, including relative or missing paths. -/
def runLn : Applet := fun prog args => do
  let (before, rest) := args.span (· != "--")
  let options := before.flatMap expandLnOptions
  let symbolic := fun (arg : String) => arg == "-s" || arg == "--symbolic"
  let noTargetDir := fun (arg : String) => arg == "-T" || arg == "--no-target-directory"
  let operands := options.filter (fun arg => !symbolic arg && !noTargetDir arg) ++ rest
  let usage := "ln [-s|--symbolic] [-T|--no-target-directory] TARGET [LINK_NAME]"
  match ← linkOperands prog usage operands with
  | .error code => return code
  | .ok files =>
      let exactName := options.any noTargetDir
      let (src, dest) ← match files with
        | [source] =>
            if exactName then
              return ← linkUsageError prog s!"missing destination file operand after {← linkQuote source}"
            pure (source, ".")
        | [source, dest] => pure (source, dest)
        | _ => return ← linkUsageError prog "expected one or two operands"
      let target : FilePath := dest
      -- With -T the link operation itself rejects any existing destination.
      let asDir ← if exactName then pure false else target.isDir
      let path := if asDir then target / baseNameOf src else target
      try
        if options.any symbolic then makeSymlink src path.toString
        else IO.FS.hardLink src path
        return exitOk
      catch e =>
        reportFileError prog path.toString e
        return exitFail

/-- Multicall registration for `ln`. -/
abbrev LnApplet := AppletTag "ln" runLn

end Lutils
