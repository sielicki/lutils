import Lutils.Shared.Common

namespace Lutils


private def overwritePass (h : IO.FS.Handle) (size : Nat) (zero : Bool) : IO Unit := do
  h.rewind
  let mut remaining := size
  while remaining > 0 do
    let count := min 65536 remaining
    let bytes ← if zero then pure (ByteArray.mk (Array.replicate count 0))
      else IO.getRandomBytes count.toUSize
    unless bytes.size == count do throw (IO.userError "short random read")
    h.write bytes
    remaining := remaining - count
  h.flush

/-- Best-effort in-place overwrite of a single ordinary file. -/
def runShred : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "shred [-n N] [-z] FILE" args then return code
  let mut count := 3
  let mut zero := false
  let mut rest := args
  try
    while rest.length > 1 do
      match rest with
      | "-n" :: raw :: more =>
          let some n := raw.toNat? | throw (IO.userError "invalid iteration count")
          count := n
          rest := more
      | "-z" :: more =>
          zero := true
          rest := more
      | _ => throw (IO.userError "expected [-n N] [-z] FILE")
    let [file] := rest | throw (IO.userError "missing file")
    if file.startsWith "-" then throw (IO.userError "expected a file operand")
    let path : System.FilePath := file
    let md ← path.symlinkMetadata
    unless md.type == .file && md.numLinks == 1 do
      throw (IO.userError "requires a regular file with one link")
    let h ← IO.FS.Handle.mk path .readWrite
    for _ in [:count] do overwritePass h md.byteSize.toNat false
    if zero then overwritePass h md.byteSize.toNat true
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Multicall registration for `shred`. -/
abbrev ShredApplet := AppletTag "shred" runShred

end Lutils
