-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Envdir

namespace Lutils

def runEnvdir : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "envdir DIR COMMAND [ARG]..." (args.take 1) then
    return code
  let dir :: cmd :: argv := args | do
    reportError prog "expected a directory and a command"
    return exitFail
  launchWithEnvdir prog (some dir) false cmd argv

abbrev EnvdirApplet := AppletTag "envdir" runEnvdir

end Lutils
