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

/-- `stat [-L|--dereference] [-c FORMAT] [--] FILE...` reports each link's own
metadata by default. Following links leaves the operand name in `%n` unchanged. -/
def runStat : Applet := fun prog args => do
  let usage := "stat [-L|--dereference] [-c FORMAT] [--] FILE..."
  if let some code ← handleMetaFlags prog usage args then return code
  let mut fmt := "  File: %n\n  Size: %s\tLinks: %h\t%F"
  let mut followLinks := false
  let mut needFormat := false
  let mut parseOptions := true
  let mut filesRev : List String := []
  for arg in args do
    if needFormat then
      fmt := arg
      needFormat := false
    else if parseOptions && arg == "--" then
      parseOptions := false
    else if parseOptions && (arg == "-L" || arg == "--dereference") then
      followLinks := true
    else if parseOptions && (arg == "-c" || arg == "-Lc") then
      if arg == "-Lc" then followLinks := true
      needFormat := true
    else if parseOptions && arg.startsWith "-" then
      reportError prog s!"unsupported option '{arg}'"
      return exitFail
    else
      filesRev := arg :: filesRev
  if needFormat then
    reportError prog "option '-c' requires a format"
    return exitFail
  let files := filesRev.reverse
  if files.isEmpty then
    reportError prog "expected file operands"
    return exitFail
  let mut status := exitOk
  for file in files do
    try
      let path : System.FilePath := file
      let md ← if followLinks then path.metadata else path.symlinkMetadata
      match formatStat fmt file md with
      | .ok text => IO.println text
      | .error reason => throw (IO.userError reason)
    catch e =>
      reportFileError prog file e
      status := exitFail
  return status

/-- Multicall registration for `stat`. -/
abbrev StatApplet := AppletTag "stat" runStat

end Lutils
