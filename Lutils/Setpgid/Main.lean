-- SPDX-License-Identifier: Apache-2.0
/-
Usage: setpgid [-f|--foreground] [--] COMMAND [ARG...]
Run COMMAND in a new process group. With -f, make that group the foreground
group of the controlling terminal if one is available.
-/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runSetpgid : Applet :=
  command "setpgid [-f|--foreground] [--] COMMAND [ARG...]" fun args => do
    match args with
    | "-f" :: cmd | "--foreground" :: cmd => launch "setpgid" "foreground" cmd
    | _ => launch "setpgid" "" args

/-- Standalone entry point for `setpgid`. -/
abbrev SetpgidApplet := AppletTag "setpgid" runSetpgid

end Lutils
