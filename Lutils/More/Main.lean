/- more utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

/-- Noninteractive more preserves bytes without materializing input. -/
def runMore : Applet := TextApplet.run "more [FILE]..." fun args => do
  let opts ← TextApplet.parse args [] []
  for file in operandsOrStdin opts.operands do
    if opts.operands.length > 1 then
      putStr s!"::::::::::::::\n{file}\n::::::::::::::\n"
    runByteStream file ByteChunkSize.fourMiB ByteStreamTransducer.identity
  return exitOk

/-- Multicall registration for `more`. -/
abbrev MoreApplet := AppletTag "more" runMore

end Lutils
