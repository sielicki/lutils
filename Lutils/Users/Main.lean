-- SPDX-License-Identifier: Apache-2.0
/- users [--] [FILE] lists sorted login names from FILE or the system utmp database. -/
import Lutils.Shared.Posix
import Lutils.Shared.Sessions

namespace Lutils

open Posix

def runUsers : Applet := command "users [--] [FILE]" fun args => do
  let (before, after) := splitDoubleDash args
  for arg in before do
    if arg.startsWith "-" && arg != "-" then
      let message := if arg.startsWith "--" then
          s!"unrecognized option '{arg}'"
        else
          s!"invalid option -- '{(arg.drop 1).take 1}'"
      invalid s!"{message}\nTry 'users --help' for more information."
  let rows ← sessions (before ++ after) false
  let names := rows.map fun row =>
    let name := (row.splitOn "\t").headD ""
    (name.dropEndWhile ' ').copy
  if !names.isEmpty then IO.println (" ".intercalate (names.mergeSort (· ≤ ·)))

/-- Standalone entry point for `users`. -/
abbrev UsersApplet := AppletTag "users" runUsers

end Lutils
