-- SPDX-License-Identifier: Apache-2.0
import Lutils.Setarch.Main

namespace Lutils

-- Even without a separator, only the first word can request linux32's help or version.
#guard (Setarch.parse ["linux32", "cmd", "--help", "-R", "--"]).toOption.any fun child =>
  child.compat32 && child.program == "cmd" && child.args == ["--help", "-R", "--"]

def runLinux32 : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "linux32 [--] COMMAND [ARG]..." (args.take 1) then
    return code
  runSetarch prog ("linux32" :: args)

abbrev Linux32Applet := AppletTag "linux32" runLinux32

end Lutils
