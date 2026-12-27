-- SPDX-License-Identifier: Apache-2.0
/- Cp utility implementation. -/
import Lutils.Shared.Common
import Lutils.Shared.Copy
import Lutils.Shared.Backup

namespace Lutils

/-- Copy sources into a directory or to an exact destination. -/
def runCp : Applet := fun prog args => do
  let (opts, backups) ← match parseBackupDestinationArgs args with
    | .ok opts => pure opts
    | .error message =>
        reportError prog message
        return exitFail
  if let some code ← handleMetaFlags prog "cp [OPTION]... SOURCE... DEST" opts.flags then
    return code
  let mut recursive := false
  let mut links : Option CopyLinks := none
  let mut update := false
  let mut skipExisting := false
  let mut policy := CopyPolicy.overwrite
  let hardLinks ← IO.mkRef ({} : CopyHardLinks)
  let mut attrs : CopyAttributes := {}
  for flag in opts.flags do
    if flag.startsWith "--preserve=" || flag.startsWith "--no-preserve=" then
      let enabled := flag.startsWith "--preserve="
      let mode := if enabled then CopyMode.preserve else CopyMode.defaults
      let names := (flag.dropWhile (· != '=')).drop 1
      for name in names.copy.splitOn "," do
        match name with
        | "mode" => attrs := { attrs with mode := mode }
        | "ownership" => attrs := { attrs with owner := enabled }
        | "timestamps" => attrs := { attrs with timestamps := enabled }
        | "xattr" => attrs := { attrs with xattrs := if enabled then .required else .skip }
        | "links" => attrs := { attrs with hardLinks := if enabled then some hardLinks else none }
        | "all" =>
            attrs := { attrs with
              mode := mode
              owner := enabled
              timestamps := enabled
              xattrs := if enabled then attrs.xattrs.includeAll false else .skip
              hardLinks := if enabled then some hardLinks else none }
        | _ =>
            reportError prog s!"unsupported attribute '{name}'"
            return exitFail
      continue
    match flag with
    | "-r" | "-R" | "--recursive" => recursive := true
    | "-a" | "--archive" =>
        recursive := true
        links := some .preserve
        attrs := { attrs with
          mode := .preserve
          owner := true
          timestamps := true
          hardLinks := some hardLinks
          xattrs := attrs.xattrs.includeAll true }
    | "-p" | "--preserve" => attrs := { attrs with mode := .preserve, owner := true, timestamps := true }
    | "-d" =>
        links := some .preserve
        attrs := { attrs with hardLinks := some hardLinks }
    | "--reflink=auto" => attrs := { attrs with cloneAuto := true }
    | "--reflink=never" => attrs := { attrs with cloneAuto := false }
    | "-l" | "--link" => attrs := { attrs with linkSource := true }
    | "-H" => links := some .arguments
    | "-L" | "--dereference" => links := some .follow
    | "-P" | "--no-dereference" => links := some .preserve
    | "-i" | "--interactive" => policy := .interactive
    | "-n" | "--no-clobber" => policy := .noClobber
    | "-u" | "--update" | "--update=older" =>
        update := true
        skipExisting := false
    | "--update=none" => skipExisting := true
    | "--update=all" =>
        update := false
        skipExisting := false
    | "-f" | "--force" => attrs := { attrs with force := true }
    | "--remove-destination" => attrs := { attrs with removeDestination := true }
    | "-v" | "--verbose" => attrs := { attrs with verbose := true }
    | _ =>
        reportError prog s!"invalid option -- '{flag}'"
        return exitFail
  if skipExisting then policy := .noClobber
  if policy == .noClobber && backups.enabled then
    reportError prog "--backup is mutually exclusive with -n or --update=none"
    return exitFail
  match ← backups.resolve.toBaseIO with
  | .ok backup => attrs := { attrs with backup }
  | .error e =>
      reportError prog (describeError e)
      return exitFail
  let mode := links.getD (if recursive then .preserve else .follow)
  opts.forSources prog fun src target =>
    copyRecursive prog src target policy update mode recursive attrs

/-- Standalone entry point for `cp`. -/
abbrev CpApplet := AppletTag "cp" runCp

end Lutils
