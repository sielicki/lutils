-- SPDX-License-Identifier: Apache-2.0
/- more utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

/-- Noninteractive more preserves bytes without materializing input. -/
def runMore : Applet := TextApplet.run "more [FILE]..." fun args => do
  let opts ← TextApplet.parse args [] []
  -- util-linux reads a redirected stream before any named files. The
  -- stream counts as the first input but has no filename banner.
  let piped := !(← (← IO.getStdin).isTty)
  if piped || opts.operands.isEmpty then
    runByteStream "-" ByteChunkSize.fourMiB ByteStreamTransducer.identity
  for file in opts.operands do
    if piped || opts.operands.length > 1 then
      putStr s!"::::::::::::::\n{file}\n::::::::::::::\n"
    runByteStream file ByteChunkSize.fourMiB ByteStreamTransducer.identity
  return exitOk

/-- Standalone entry point for `more`. -/
abbrev MoreApplet := AppletTag "more" runMore

end Lutils
