-- SPDX-License-Identifier: Apache-2.0
/- setsid [-f|--fork] [--] COMMAND [ARG]... -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

/-- Start a new session, forking when requested or when already a process group leader. -/
def runSetsid : Applet := command "setsid [-f|--fork] [--] COMMAND [ARG]..." fun args => do
  match args with
  | "-f" :: rest | "--fork" :: rest => launch (.setsid true) rest
  | _ => launch (.setsid false) args

/-- Standalone entry point for `setsid`. -/
abbrev SetsidApplet := AppletTag "setsid" runSetsid

end Lutils
