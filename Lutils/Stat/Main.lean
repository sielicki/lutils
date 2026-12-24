import Lutils.Shared.Common

namespace Lutils


private def formatStat (fmt name : String) (md : IO.FS.Metadata) : Except String String := do
  let mut out := ""
  let mut percent := false
  for c in fmt.toList do
    if percent then
      percent := false
      let text ← match c with
        | '%' => pure "%"
        | 's' => pure (toString md.byteSize)
        | 'n' => pure name
        | 'h' => pure (toString md.numLinks)
        | 'Y' => pure (toString md.modified.sec)
        | 'X' => pure (toString md.accessed.sec)
        | 'F' =>
            pure (match md.type with
              | .file => if md.byteSize == 0 then "regular empty file" else "regular file"
              | .dir => "directory"
              | .symlink => "symbolic link"
              | .other => "special file")
        | _ => throw s!"unsupported format %{c}"
      out := out ++ text
    else if c == '%' then percent := true
    else out := out.push c
  if percent then throw "incomplete format"
  return out

def runStat : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "stat [-c FORMAT] FILE..." args then return code
  let (fmt, files) := match args with
    | "-c" :: fmt :: more => (fmt, more)
    | _ => ("  File: %n\n  Size: %s\tLinks: %h\t%F", args)
  if files.isEmpty || files.any (·.startsWith "-") then
    reportError prog "expected file operands"
    return exitFail
  let mut status := exitOk
  for file in files do
    try
      let path : System.FilePath := file
      let result := formatStat fmt file (← path.symlinkMetadata)
      match result with
      | .ok text => IO.println text
      | .error reason => throw (IO.userError reason)
    catch e =>
      reportFileError prog file e
      status := exitFail
  return status

/-- Multicall registration for `stat`. -/
abbrev StatApplet := AppletTag "stat" runStat

end Lutils
