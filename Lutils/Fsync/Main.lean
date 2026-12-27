-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Posix

namespace Lutils

@[extern "lu_fdatasync"] private opaque fsyncData (path : @& String) : IO Unit

/-- Flush each specified file, preserving failures across later successes. -/
def runFsync : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "fsync [-d] FILE..." args then return code
  let (before, rest) := splitDoubleDash args
  let (options, files) := before.partition (· == "-d")
  if files.any (fun f => f.startsWith "-" && f != "-") then
    reportError prog "unsupported option"
    return exitFail
  if files.isEmpty && rest.isEmpty then
    reportError prog "missing file operand"
    return exitFail
  let mut code := exitOk
  for path in files ++ rest do
    try
      if options.isEmpty then Posix.syncFile path else fsyncData path
    catch e =>
      match e with
      | .otherError _ msg => reportError prog s!"{path}: {msg}"
      | _ => reportError prog s!"can't open '{path}': {describeError e}"
      code := exitFail
  return code

abbrev FsyncApplet := AppletTag "fsync" runFsync

end Lutils
