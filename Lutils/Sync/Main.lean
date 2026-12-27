-- SPDX-License-Identifier: Apache-2.0
/- sync [[-d | --data] [--] FILE...] -/
import Lutils.Shared.Posix
import Lutils.Shared.PathQuote

namespace Lutils

open Posix

@[extern "lu_fdatasync"] private opaque syncData (path : @& String) : IO Unit

/-- With -d or --data, sync file data and only the metadata needed to retrieve it. -/
def runSync : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "sync [[-d | --data] [--] FILE...]" (args.take 1) then
    return code
  if args.isEmpty then
    syncAll
    return exitOk
  let (before, rest) := splitDoubleDash args
  let (flags, files) := before.partition (fun arg => arg == "-d" || arg == "--data")
  if files.any (fun p => p.startsWith "-" && p != "-") then
    reportError prog "unsupported option"
    return exitFail
  if files.isEmpty && rest.isEmpty then
    reportError prog "missing file operand"
    return exitFail
  let unicode ← unicodeLocale
  let mut code := exitOk
  for path in files ++ rest do
    try
      if flags.isEmpty then syncFile path else syncData path
    catch e =>
      let name := shellQuotePath path unicode
      match e with
      | .otherError _ msg => reportError prog s!"error syncing {name}: {msg}"
      | _ => reportError prog s!"error opening {name}: {describeError e}"
      code := exitFail
  return code

/-- Standalone entry point for `sync`. -/
abbrev SyncApplet := AppletTag "sync" runSync

end Lutils
