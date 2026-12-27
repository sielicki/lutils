-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils

@[extern "lu_runlevel"] private opaque runlevelRecord (file : @& String) : IO (Option UInt32)

/-- The high byte holds the previous level, or zero when there was none. -/
def runRunlevel : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "runlevel [FILE]" args then return code
  if args.length > 1 then
    reportError prog "expected a single login database"
    return exitFail
  let path := args.headD "/var/run/utmp"
  let some record ← runlevelRecord path | do
    IO.println "unknown"
    return exitFail
  let prev := (record >>> 8).toUInt8
  writeStdout (ByteArray.mk #[if prev == 0 then 78 else prev, 32, record.toUInt8, 10])
  return exitOk

abbrev RunlevelApplet := AppletTag "runlevel" runRunlevel

end Lutils
