/- Cp utility implementation. -/
import Lutils.Shared.Common
import Lutils.Shared.Copy
import Lutils.Shared.Destination

namespace Lutils

/-- Copy sources into a directory or to an exact destination. -/
def runCp : Applet := fun prog args => do
  let opts ← match parseDestinationArgs args with
    | .ok opts => pure opts
    | .error message =>
        reportError prog message
        return exitFail
  if let some code ← handleMetaFlags prog "cp [OPTION]... SOURCE... DEST" opts.flags then
    return code
  let mut recursive := false
  let mut links : Option CopyLinks := none
  let mut update := false
  let mut policy := CopyPolicy.overwrite
  for flag in opts.flags do
    match flag with
    | "-r" | "-R" | "--recursive" => recursive := true
    | "-a" | "--archive" =>
        recursive := true
        links := some .preserve
    | "-L" | "--dereference" => links := some .follow
    | "-P" | "--no-dereference" => links := some .preserve
    | "-i" | "--interactive" => policy := .interactive
    | "-n" | "--no-clobber" => policy := .noClobber
    | "-u" | "--update" => update := true
    | "-f" | "--force" | "-v" | "--verbose" => pure ()
    | _ =>
        reportError prog s!"invalid option -- '{flag}'"
        return exitFail
  let mode := links.getD (if recursive then .preserve else .follow)
  opts.forSources prog fun src target =>
    copyRecursive prog src target policy update mode recursive

/-- Multicall registration for `cp`. -/
abbrev CpApplet := AppletTag "cp" runCp

end Lutils
