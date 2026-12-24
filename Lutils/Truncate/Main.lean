import Lutils.Shared.Common

namespace Lutils


open System (FilePath)

/-- Advance to the requested size in bounded reads, then shrink or zero-fill. -/
private def resizeFile (path : FilePath) (size : Nat) (noCreate : Bool) : IO Unit := do
  let result ← path.symlinkMetadata.toBaseIO
  if let .error (.noFileOrDirectory ..) := result then
    if noCreate then return ()
  let h ← match result with
    | .ok md =>
        unless md.type == .file && md.numLinks == 1 do
          throw (IO.userError "requires a regular file with one link")
        IO.FS.Handle.mk path .readWrite
    | .error (.noFileOrDirectory ..) => IO.FS.Handle.mk path .writeNew
    | .error e => throw e
  let mut remaining := size
  while result.isOk && remaining > 0 do
    let bytes ← h.read (min remaining 65536).toUSize
    if bytes.isEmpty then break
    remaining := remaining - bytes.size
  if remaining == 0 then
    h.truncate
  else
    while remaining > 0 do
      let count := min 65536 remaining
      h.write (ByteArray.mk (Array.replicate count 0))
      remaining := remaining - count
    h.flush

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
  let (moreFlags, files) := operands.partition isNoCreate
  let noCreate := !flags.isEmpty || !moreFlags.isEmpty
  if files.isEmpty || files.any (·.startsWith "-") then
    reportError prog "expected file operands"
    return exitFail
  let mut status := exitOk
  for file in files do
    try resizeFile file size noCreate
    catch e =>
      reportFileError prog file e
      status := exitFail
  return status

/-- Multicall registration for `truncate`. -/
abbrev TruncateApplet := AppletTag "truncate" runTruncate

end Lutils
