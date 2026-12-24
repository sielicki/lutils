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

private def parseIterations (raw : String) : IO Nat := do
  let some n := raw.toNat? | throw (IO.userError "invalid iteration count")
  return n

/-- `shred [-n N | --iterations=N] [-z | --zero] FILE` overwrites one single-link
regular file in place. Three random passes by default, with an optional final zero pass. -/
def runShred : Applet := fun prog args => do
  let usage := "shred [-n N | --iterations=N] [-z | --zero] FILE"
  if let some code ← handleMetaFlags prog usage args then return code
  let mut count := 3
  let mut zero := false
  let mut rest := args
  try
    while rest.length > 1 do
      match rest with
      | "-n" :: raw :: more | "--iterations" :: raw :: more =>
          count ← parseIterations raw
          rest := more
      | "-z" :: more | "--zero" :: more =>
          zero := true
          rest := more
      | option :: more =>
          unless option.startsWith "--iterations=" do
            throw (IO.userError s!"expected {usage}")
          count ← parseIterations (option.drop "--iterations=".length).copy
          rest := more
      | [] => break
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
