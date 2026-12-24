import Lutils.Shared.Common

namespace Lutils

@[extern "lu_shred_open"] private opaque openTarget (path : @& String) : IO (UInt32 × UInt64)
@[extern "lu_shred_write"] private opaque writeChunk (fd : UInt32) (size offset : UInt64)
    (bytes : @& ByteArray) : IO Unit
@[extern "lu_shred_sync"] private opaque syncTarget (fd : UInt32) : IO Unit
@[extern "lu_shred_close"] private opaque closeTarget (fd : UInt32) : IO Unit

private def overwritePass (fd : UInt32) (size : UInt64) (zero : Bool) : IO Unit := do
  let mut offset := 0
  while offset < size.toNat do
    let count := min 65536 (size.toNat - offset)
    let bytes ← if zero then pure (ByteArray.mk (Array.replicate count 0))
      else IO.getRandomBytes count.toUSize
    unless bytes.size == count do throw (IO.userError "short random read")
    writeChunk fd size offset.toUInt64 bytes
    offset := offset + count
  syncTarget fd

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
    let (fd, size) ← openTarget file
    try
      for _ in [:count] do overwritePass fd size false
      if zero then overwritePass fd size true
    finally
      closeTarget fd
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Multicall registration for `shred`. -/
abbrev ShredApplet := AppletTag "shred" runShred

end Lutils
