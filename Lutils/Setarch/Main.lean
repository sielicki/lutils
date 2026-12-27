-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Posix

namespace Lutils

@[extern "lu_setarch_exec"] private opaque archExec
    (compat32 : Bool) (args : @& Array String) : IO Unit

/-- Accept only uname emulation modes. All arguments after the program belong to it. -/
def runSetarch : Applet := Posix.command "setarch linux32|linux64 [--] COMMAND [ARG]..." fun args => do
  let mode :: rest := args | Posix.invalid "missing personality"
  unless mode == "linux32" || mode == "linux64" do Posix.invalid "unknown personality"
  let command ← match rest with
    | "--" :: tail => pure tail
    | first :: _ =>
      if first.startsWith "-" then Posix.invalid "unsupported option" else pure rest
    | [] => pure []
  if command.isEmpty then Posix.invalid "missing command"
  archExec (mode == "linux32") command.toArray

abbrev SetarchApplet := AppletTag "setarch" runSetarch

end Lutils
