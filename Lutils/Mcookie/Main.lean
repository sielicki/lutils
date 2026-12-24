import Lutils.Shared.Common

namespace Lutils

/-- `mcookie [-v | --verbose]` prints a 128-bit cookie. Verbose mode reports
the byte count and random device on stderr. -/
def runMcookie : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "mcookie [-v | --verbose]" args then return code
  let (options, operands) := splitDoubleDash args
  unless operands.isEmpty && options.all (fun arg => arg == "-v" || arg == "--verbose") do
    reportError prog "expected only -v or --verbose"
    return exitFail
  try
    let device := "/dev/urandom"
    let h ← IO.FS.Handle.mk device .read
    let bytes ← h.read 16
    unless bytes.size == 16 do throw (IO.userError s!"short read from {device}")
    if !options.isEmpty then
      IO.eprintln s!"Got {bytes.size} bytes from {device}"
    IO.println (hexEncode bytes)
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Multicall registration for `mcookie`. -/
abbrev McookieApplet := AppletTag "mcookie" runMcookie

end Lutils
