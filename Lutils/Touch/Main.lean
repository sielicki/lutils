import Lutils.Shared.Common

namespace Lutils

@[extern "lu_touch"] private opaque touchPath (file : @& String)
    (noCreate access modify : Bool) : IO Unit

/-- `touch [-am] [-c|--no-create] FILE...` sets access (-a) or modification (-m)
times to now. By default it sets both and creates missing files unless given -c. -/
def runTouch : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "touch [-am] [-c|--no-create] FILE..." args then return code
  let (before, positional) := splitDoubleDash args
  let mut noCreate := false
  let mut access := false
  let mut modify := false
  let mut files := []
  for arg in before do
    if arg == "--no-create" then
      noCreate := true
    else if arg == "-" then
      reportError prog s!"unsupported option '{arg}'"
      return exitFail
    else if arg.startsWith "-" then
      for c in arg.toList.drop 1 do
        match c with
        | 'a' => access := true
        | 'm' => modify := true
        | 'c' => noCreate := true
        | _ =>
            reportError prog s!"unsupported option '{arg}'"
            return exitFail
    else
      files := arg :: files
  if files.isEmpty && positional.isEmpty then
    reportError prog "missing operand"
    return exitFail
  let mut code := exitOk
  for file in files.reverse ++ positional do
    try
      touchPath file noCreate access modify
    catch e =>
      reportFileError prog file e
      code := exitFail
  return code

/-- Multicall registration for `touch`. -/
abbrev TouchApplet := AppletTag "touch" runTouch

end Lutils
