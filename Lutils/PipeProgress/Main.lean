-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Calendar

namespace Lutils

@[extern "lu_pipe_chunk"] private opaque pipeChunk : IO ByteArray

/-- Stream binary input, reporting activity at most once per clock second. -/
def runPipeProgress : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "pipe_progress" args then return code
  try
    let err ← IO.getStderr
    let mut previous ← Calendar.now
    repeat
      let bytes ← pipeChunk
      if bytes.isEmpty then break
      let now ← Calendar.now
      if now != previous then
        err.putStr "."
        err.flush
        previous := now
      writeStdout bytes
    err.putStrLn ""
    err.flush
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

abbrev PipeProgressApplet := AppletTag "pipe_progress" runPipeProgress

end Lutils
