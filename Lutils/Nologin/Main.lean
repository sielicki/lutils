-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils

private def nologinFlag : List String → MetaFlag
  | [] | "--" :: _ => .none
  | "-h" :: _ | "--help" :: _ => .help
  | "-V" :: _ | "--version" :: _ => .version
  -- Shell option values are data, even when they look like flags.
  | "-c" :: _ :: rest | "--command" :: _ :: rest
  | "--init-file" :: _ :: rest | "--rcfile" :: _ :: rest => nologinFlag rest
  | _ :: rest => nologinFlag rest

/-- `nologin [-c COMMAND] [-h|--help] [-V|--version]` never runs a command
and always returns 1, including when displaying help or version information. -/
def runNologin : Applet := fun prog args => do
  match nologinFlag args with
  | .help =>
      IO.println s!"Usage: {prog} [options]"
      IO.println "Refuse login and always exit with status 1."
      IO.println "  -c, --command COMMAND  ignore the supplied command"
      IO.println "  -h, --help             show this help"
      IO.println "  -V, --version          show version information"
  | .version => discard (versionAndExit prog)
  | .none => IO.println "This account is currently not available."
  return exitFail

/-- Standalone entry point for `nologin`. -/
abbrev NologinApplet := AppletTag "nologin" runNologin

end Lutils
