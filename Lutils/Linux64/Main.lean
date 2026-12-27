-- SPDX-License-Identifier: Apache-2.0
import Lutils.Setarch.Main

namespace Lutils

/-- Only a leading meta flag belongs to linux64. Setarch handles `--` and the command. -/
def runLinux64 : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "linux64 [--] COMMAND [ARG]..." (args.take 1) then
    return code
  runSetarch prog ("linux64" :: args)

abbrev Linux64Applet := AppletTag "linux64" runLinux64

end Lutils
