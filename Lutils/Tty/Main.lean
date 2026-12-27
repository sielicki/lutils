-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils

private def isTtyQuietOption (arg : String) : Bool :=
  arg == "--silent" || arg == "--quiet" ||
    (arg.startsWith "-s" && (arg.toList.drop 2).all (· == 's'))

/-- `tty [-s|--silent|--quiet]... [--]` reports the terminal on stdin.
Repeated or grouped quiet flags suppress output without changing the status. -/
def runTty : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "tty [-s|--silent|--quiet]... [--]" args then return code
  let (options, operands) := splitDoubleDash args
  unless operands.isEmpty && options.all isTtyQuietOption do
    reportError prog "expected no operands"
    return exitUsage
  let quiet := !options.isEmpty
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

/-- Standalone entry point for `tty`. -/
abbrev TtyApplet := AppletTag "tty" runTty

end Lutils
