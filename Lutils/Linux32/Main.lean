-- SPDX-License-Identifier: Apache-2.0
import Lutils.Setarch.Main

namespace Lutils

def runLinux32 : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "linux32 [--] COMMAND [ARG]..." (args.take 1) then
    return code
  runSetarch prog ("linux32" :: args)

abbrev Linux32Applet := AppletTag "linux32" runLinux32

end Lutils
