-- SPDX-License-Identifier: Apache-2.0
import Lutils.Ls.Main

namespace Lutils

open System (FilePath)

private def showDetails (name : String) (p : FilePath) : IO Unit := do
  let md ← p.symlinkMetadata
  IO.println s!"{md.numLinks}\t{md.byteSize}\t{md.modified.sec}\t{name}"

/-- `vdir [-l|-1] [-A|--almost-all] [FILE]...` lists metadata by default.
`-A` includes hidden entries except `.` and `..`. -/
def runVdir : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "vdir [-l|-1] [-A|--almost-all] [FILE]..." args then return code
  let (before, positional) := splitDoubleDash args
  let (flags, files) := before.partition (fun s => s.startsWith "-" && s != "-")
  if flags.any (fun s => !s.startsWith "--" && s.toList.contains '1') then
    return ← runLs prog args
  let mut almostAll := false
  for flag in flags do
    if flag == "--almost-all" then
      almostAll := true
    else
      for c in flag.toList.drop 1 do
        match c with
        | 'A' => almostAll := true
        | 'l' => pure ()
        | _ =>
          reportError prog s!"invalid option '{flag}'"
          return exitFail
  let paths := files ++ positional
  let mut code := exitOk
  for name in (if paths.isEmpty then ["."] else paths) do
    let path : FilePath := name
    try
      if (← path.symlinkMetadata).type == .dir then
        if paths.length > 1 then IO.println s!"{name}:"
        let entries ← path.readDir
        for entry in entries.qsort (fun a b => a.fileName < b.fileName) do
          if almostAll || !entry.fileName.startsWith "." then showDetails entry.fileName entry.path
      else showDetails name path
    catch e =>
      reportFileError prog name e
      code := exitFail
  return code

/-- Standalone entry point for `vdir`. -/
abbrev VdirApplet := AppletTag "vdir" runVdir

end Lutils
