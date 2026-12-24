import Lutils.Shared.Common

namespace Lutils

@[extern "lu_touch"] private opaque touchPath (file : @& String) (noCreate : Bool) : IO Unit

/-- Set access and modification times to now, creating missing files unless -c was given. -/
def runTouch : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "touch [-c] FILE..." args then return code
  let (before, positional) := splitDoubleDash args
  let noCreate := before.contains "-c" || before.contains "--no-create"
  let mut files := []
  for arg in before do
    if arg == "-c" || arg == "--no-create" then continue
    if arg.startsWith "-" then
      reportError prog s!"unsupported option '{arg}'"
      return exitFail
    files := arg :: files
  if files.isEmpty && positional.isEmpty then
    reportError prog "missing operand"
    return exitFail
  let mut code := exitOk
  for file in files.reverse ++ positional do
    try
      touchPath file noCreate
    catch e =>
      reportFileError prog file e
      code := exitFail
  return code

/-- Multicall registration for `touch`. -/
abbrev TouchApplet := AppletTag "touch" runTouch

end Lutils
