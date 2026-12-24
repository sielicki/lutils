import Lutils.Ls.Main

namespace Lutils

open System (FilePath)

private def showDetails (name : String) (p : FilePath) : IO Unit := do
  let md ← p.symlinkMetadata
  IO.println s!"{md.numLinks}\t{md.byteSize}\t{md.modified.sec}\t{name}"

/-- Display the metadata available through Lean for each directory entry. -/
def runVdir : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "vdir [-1] [FILE]..." args then return code
  let (before, positional) := splitDoubleDash args
  if before.contains "-1" then return ← runLs prog args
  if before.any (fun s => s.startsWith "-" && s != "-l") then
    reportError prog "supported listing modes are -l and -1"
    return exitFail
  let paths := before.filter (· != "-l") ++ positional
  let mut code := exitOk
  for name in (if paths.isEmpty then ["."] else paths) do
    let path : FilePath := name
    try
      if (← path.symlinkMetadata).type == .dir then
        if paths.length > 1 then IO.println s!"{name}:"
        let entries ← path.readDir
        for entry in entries.qsort (fun a b => a.fileName < b.fileName) do
          unless entry.fileName.startsWith "." do showDetails entry.fileName entry.path
      else showDetails name path
    catch e =>
      reportFileError prog name e
      code := exitFail
  return code

/-- Multicall registration for `vdir`. -/
abbrev VdirApplet := AppletTag "vdir" runVdir

end Lutils
