import Lutils.Shared.Common

namespace Lutils


def runTty : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "tty [-s]" args then return code
  let quiet := args == ["-s"] || args == ["--silent"] || args == ["--quiet"]
  if !quiet && !args.isEmpty then
    reportError prog "expected no operands"
    return exitUsage
  unless ← (← IO.getStdin).isTty do
    if !quiet then IO.println "not a tty"
    return exitFail
  if !quiet then
    try
      IO.println (← IO.FS.realPath "/proc/self/fd/0")
    catch e =>
      reportError prog (describeError e)
      return exitUsage
  return exitOk

/-- Multicall registration for `tty`. -/
abbrev TtyApplet := AppletTag "tty" runTty

end Lutils
