-- SPDX-License-Identifier: Apache-2.0
/- chroot utility. -/
import Lutils.Shared.ExecStatus
import Lutils.Shared.Posix

namespace Lutils

def runChroot : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "chroot [--] NEWROOT COMMAND..." (args.take 1) then
    return code
  let terminated := args.head? == some "--"
  let operands := if terminated then args.drop 1 else args
  let dir :: cmd := operands | do
    reportError prog "missing operand"
    IO.eprintln s!"Try '{prog} --help' for more information."
    return ExecStatus.wrapperFailed
  if !terminated && dir.startsWith "-" && dir != "-" then
    reportError prog "unsupported option"
    return ExecStatus.wrapperFailed
  if cmd.isEmpty then
    reportError prog "missing command"
    return ExecStatus.wrapperFailed
  try
    -- Option parsing ends at NEWROOT. Preserve even a literal "--" command.
    Posix.launch (.chroot dir) cmd
    return exitOk
  catch e =>
    let name := dir.replace "'" "'\\''"
    reportError prog s!"cannot change root directory to '{name}': {describeError e}"
    return ExecStatus.wrapperFailed

/-- Standalone entry point for `chroot`. -/
abbrev ChrootApplet := AppletTag "chroot" runChroot

end Lutils
