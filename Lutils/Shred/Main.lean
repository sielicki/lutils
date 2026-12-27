-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common
import Lutils.Shred.Plan

namespace Lutils

@[extern "lu_shred_open"] private opaque openTarget (path : @& String) : IO (UInt32 × Nat × Int)
@[extern "lu_shred_write"] private opaque writeSome (fd : UInt32) (expected position : UInt64)
    (bytes : @& ByteArray) (skip : USize) : IO Nat
@[extern "lu_shred_sync"] private opaque syncTarget (fd : UInt32) : IO Unit
@[extern "lu_shred_close"] private opaque closeTarget (fd : UInt32) : IO Unit

/-- Retry a short write with the unconsumed part of the same buffer. -/
private def writeChunk (fd : UInt32) (initialSize offset : Nat) (bytes : ByteArray) :
    IO Unit := go 0
where
  go (written : Nat) : IO Unit :=
    if _more : written < bytes.size then do
      let position := offset + written
      let expected := Shred.expectedSize initialSize position
      let n ← writeSome fd expected.toUInt64 position.toUInt64 bytes written.toUSize
      if _ok : 0 < n ∧ n ≤ bytes.size - written then
        go (written + n)
      else throw (IO.userError "short write")
    else pure ()
  termination_by bytes.size - written
  decreasing_by omega

private def overwritePass (fd : UInt32) (initialSize size : Nat) (zero : Bool) :
    IO Unit := go 0
where
  go (offset : Nat) : IO Unit :=
    if _more : offset < size then do
      let count := Shred.chunkSize size offset
      let bytes ← if zero then pure (ByteArray.mk (Array.replicate count 0))
        else IO.getRandomBytes count.toUSize
      unless bytes.size == count do throw (IO.userError "short random read")
      writeChunk fd initialSize offset bytes
      go (offset + count)
    else syncTarget fd
  termination_by size - offset
  decreasing_by
    have := Shred.chunk_bounds size offset _more
    omega

/-- Overwrite one single-link regular file in place. Round the length up to a full
block unless the caller requests the exact size. -/
def runShred : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog Shred.usage args then return code
  try
    let request ← IO.ofExcept (Shred.parse args)
    let opts := request.options
    let (fd, size, block) ← openTarget request.file
    try
      let passes := if opts.zero then opts.count + 1 else opts.count
      let mut expected := size
      for target in Shred.overwriteSizes size (Shred.blockSize block) opts.exactSize do
        for i in [:passes] do
          overwritePass fd expected target (i == opts.count)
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
