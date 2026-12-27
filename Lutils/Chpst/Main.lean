-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Envdir

namespace Lutils

def runChpst : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "chpst [-P] [-e DIR] COMMAND [ARG]..." (args.take 1) then
    return code
  let mut rest := args
  let mut directory := none
  let mut newSession := false
  repeat
    match rest with
    | "--" :: tail =>
      rest := tail
      break
    | "-P" :: tail =>
      newSession := true
      rest := tail
    | "-e" :: dir :: tail =>
      directory := some dir
      rest := tail
    | arg :: tail =>
      if !arg.startsWith "-" then break
      if arg.startsWith "-e" && arg.length > 2 then
        directory := some (arg.drop 2).copy
        rest := tail
      else
        reportError prog s!"unsupported or incomplete option: {arg}"
        return exitFail
    | [] => break
  let cmd :: argv := rest | do
    reportError prog "missing command"
    return exitFail
  launchWithEnvdir prog directory newSession cmd argv

abbrev ChpstApplet := AppletTag "chpst" runChpst

end Lutils
