-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet
import Lutils.Strings.Stream

namespace Lutils

def runStrings : Applet := fun prog args =>
  TextApplet.run "strings [-a] [-f] [-o] [-n LEN] [-t o|d|x] [FILE]..." (fun args => do
    let opts ← IO.ofExcept (Strings.parseOptions args)
    let mut status := exitOk
    for path in operandsOrStdin opts.operands do
      try
        runByteStream path .fourMiB (Strings.transducer opts path)
      catch e =>
        if isBrokenPipe e then return exitOk
        reportFileError prog path e
        status := exitFail
    return status) prog args

/-- Standalone entry point for `strings`. -/
abbrev StringsApplet := AppletTag "strings" runStrings

end Lutils
