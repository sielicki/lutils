-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils

@[extern "lu_truncate"] private opaque resizeFile (path : @& String)
    (size : UInt64) (noCreate : Bool) : IO Unit

/-- `truncate [-c|--no-create] -s SIZE FILE...` sets an absolute byte count.
The no-create option skips missing files and still resizes existing single-link regular files. -/
def runTruncate : Applet := fun prog args => do
  let usage := "truncate [-c|--no-create] -s SIZE FILE..."
  if let some code ← handleMetaFlags prog usage args then return code
  let isNoCreate := fun (arg : String) => arg == "-c" || arg == "--no-create"
  let (flags, rest) := args.span isNoCreate
  let "-s" :: raw :: operands := rest | do
    reportError prog "expected -s SIZE FILE..."
    return exitFail
  let some size := raw.toNat? | do
    reportError prog "expected an absolute byte count"
    return exitFail
  if size >= 2 ^ 63 then
    reportError prog "byte count out of range"
    return exitFail
  let (moreFlags, files) := operands.partition isNoCreate
  let noCreate := !flags.isEmpty || !moreFlags.isEmpty
  if files.isEmpty || files.any (·.startsWith "-") then
    reportError prog "expected file operands"
    return exitFail
  let mut status := exitOk
  for file in files do
    try resizeFile file size.toUInt64 noCreate
    catch e =>
      reportFileError prog file e
      status := exitFail
  return status

/-- Standalone entry point for `truncate`. -/
abbrev TruncateApplet := AppletTag "truncate" runTruncate

end Lutils
