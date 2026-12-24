/- Cp utility implementation. -/
import Lutils.Shared.Common
import Lutils.Shared.Copy

namespace Lutils

open System (FilePath)

/-- `cp [-rRfinuLP] SOURCE... DEST` (subset). -/
def runCp : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "cp [OPTION]... SOURCE... DEST" args then
    return code
  let (before, positional) := splitDoubleDash args
  let mut recursive := false
  let mut links : Option CopyLinks := none
  let mut update := false
  let mut policy := CopyPolicy.overwrite
  let mut filesRev : List String := []
  for a in before do
    if a == "-" then
      filesRev := a :: filesRev
    else if a.startsWith "--" then
      match a with
      | "--recursive" => recursive := true
      | "--dereference" => links := some .follow
      | "--no-dereference" => links := some .preserve
      | "--force" => pure ()
      | "--verbose" => pure ()
      | "--update" => update := true
      | "--interactive" => policy := .interactive
      | "--no-clobber" => policy := .noClobber
      | "--archive" =>
          recursive := true
          links := some .preserve
      | _ =>
          reportError prog s!"invalid option -- '{a}'"
          return exitFail
    else if a.startsWith "-" && a.length > 1 then
      for c in a.toList.drop 1 do
        match c with
        | 'r' | 'R' => recursive := true
        | 'a' =>
            recursive := true
            links := some .preserve
        | 'L' => links := some .follow
        | 'P' => links := some .preserve
        | 'i' => policy := .interactive
        | 'n' => policy := .noClobber
        | 'u' => update := true
        | 'f' | 'v' => pure ()
        | _ =>
            reportError prog s!"invalid option -- '{c}'"
            return exitFail
    else
      filesRev := a :: filesRev
  let files := filesRev.reverse ++ positional
  match files.reverse with
  | [] =>
      reportError prog "missing file operand"
      IO.eprintln s!"Usage: cp [OPTION]... SOURCE... DEST"
      return exitFail
  | [src] =>
      reportError prog s!"missing destination file operand after '{src}'"
      return exitFail
  | dst :: reversedSources =>
      let srcs := reversedSources.reverse
      let dstPath : FilePath := dst
      let dstIsDir ← dstPath.isDir
      if srcs.length > 1 && !dstIsDir then
        reportError prog s!"target '{dst}' is not a directory"
        return exitFail
      let mut status := exitOk
      let mode := links.getD (if recursive then .preserve else .follow)
      for src in srcs do
        let p : FilePath := src
        let target ← copyDest p dstPath
        let code ← copyRecursive prog p target policy update mode recursive
        if code != exitOk then status := exitFail
      return status

/-- Multicall registration for `cp`. -/
abbrev CpApplet := AppletTag "cp" runCp

end Lutils
