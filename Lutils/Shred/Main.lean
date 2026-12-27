-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils

@[extern "lu_shred_open"] private opaque openTarget (path : @& String) : IO (UInt32 × UInt64 × UInt64)
@[extern "lu_shred_write"] private opaque writeChunk (fd : UInt32) (initialSize offset : UInt64)
    (bytes : @& ByteArray) : IO Unit
@[extern "lu_shred_sync"] private opaque syncTarget (fd : UInt32) : IO Unit
@[extern "lu_shred_close"] private opaque closeTarget (fd : UInt32) : IO Unit

private def overwriteSizes (size block : UInt64) (exactSize : Bool) : List UInt64 :=
  if exactSize || size == 0 then [size]
  else
    let rounded := (size.toNat + block.toNat - 1) / block.toNat * block.toNat
    let target := (min rounded (2 ^ 63 - 1)).toUInt64
    -- GNU also overwrites small files at their original size before extending them.
    if size < block then [size, target] else [target]

private def overwritePass (fd : UInt32) (initialSize size : UInt64) (zero : Bool) : IO Unit := do
  let mut offset := 0
  while offset < size.toNat do
    let count := min 65536 (size.toNat - offset)
    let bytes ← if zero then pure (ByteArray.mk (Array.replicate count 0))
      else IO.getRandomBytes count.toUSize
    unless bytes.size == count do throw (IO.userError "short random read")
    writeChunk fd initialSize offset.toUInt64 bytes
    offset := offset + count
  syncTarget fd

private def parseIterations (raw : String) : IO Nat := do
  let some n := raw.toNat? | throw (IO.userError "invalid iteration count")
  return n

/-- Overwrite one single-link regular file in place. Round the length up to a full
block unless the caller requests the exact size. -/
def runShred : Applet := fun prog args => do
  let usage := "shred [-n N | --iterations=N] [-x | --exact] [-z | --zero] FILE"
  if let some code ← handleMetaFlags prog usage args then return code
  let mut count := 3
  let mut exactSize := false
  let mut zero := false
  let mut rest := args
  try
    while rest.length > 1 do
      match rest with
      | "-n" :: raw :: more | "--iterations" :: raw :: more =>
          count ← parseIterations raw
          rest := more
      | "-x" :: more | "--exact" :: more =>
          exactSize := true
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
    let (fd, size, block) ← openTarget file
    try
      let passes := if zero then count + 1 else count
      let mut expected := size
      for target in overwriteSizes size block exactSize do
        for i in [:passes] do
          overwritePass fd expected target (i == count)
          expected := target
    finally
      closeTarget fd
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `shred`. -/
abbrev ShredApplet := AppletTag "shred" runShred

end Lutils
