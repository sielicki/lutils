/- sync [[-d | --data] [--] FILE...] -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

@[extern "lu_fdatasync"] private opaque syncData (path : @& String) : IO Unit

/-- With -d or --data, sync file data and only the metadata needed to retrieve it. -/
def runSync : Applet := command "sync [[-d | --data] [--] FILE...]" fun args => do
  if args.isEmpty then return ← syncAll
  let (before, rest) := args.span (· != "--")
  let (flags, files) := before.partition (fun arg => arg == "-d" || arg == "--data")
  forPaths (files ++ rest) (if flags.isEmpty then syncFile else syncData)

/-- Multicall registration for `sync`. -/
abbrev SyncApplet := AppletTag "sync" runSync

end Lutils
