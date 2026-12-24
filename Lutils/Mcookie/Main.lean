import Lutils.Shared.Common

namespace Lutils


/-- Read the cookie directly from the OS random device. -/
def runMcookie : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "mcookie" args then return code
  unless args.isEmpty do
    reportError prog "expected no arguments"
    return exitFail
  try
    let h ← IO.FS.Handle.mk "/dev/urandom" .read
    let bytes ← h.read 16
    unless bytes.size == 16 do throw (IO.userError "short read from /dev/urandom")
    IO.println (hexEncode bytes)
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Multicall registration for `mcookie`. -/
abbrev McookieApplet := AppletTag "mcookie" runMcookie

end Lutils
