import Lutils.Shared.Common

namespace Lutils


open System (FilePath)

/-- Advance to the requested size in bounded reads, then shrink or zero-fill. -/
private def resizeFile (path : FilePath) (size : Nat) : IO Unit := do
  match ← path.symlinkMetadata.toBaseIO with
  | .ok md =>
      unless md.type == .file do throw (IO.userError "expected a regular file")
  | .error (.noFileOrDirectory ..) => discard <| IO.FS.Handle.mk path .writeNew
  | .error e => throw e
  let h ← IO.FS.Handle.mk path .readWrite
  let mut remaining := size
  while remaining > 0 do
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

def runTruncate : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "truncate -s SIZE FILE..." args then return code
  let "-s" :: raw :: files := args | do
    reportError prog "expected -s SIZE FILE..."
    return exitFail
  let some size := raw.toNat? | do
    reportError prog "expected an absolute byte count"
    return exitFail
  if files.isEmpty || files.any (·.startsWith "-") then
    reportError prog "expected file operands"
    return exitFail
  let mut status := exitOk
  for file in files do
    try resizeFile file size
    catch e =>
      reportFileError prog file e
      status := exitFail
  return status

/-- Multicall registration for `truncate`. -/
abbrev TruncateApplet := AppletTag "truncate" runTruncate

end Lutils
