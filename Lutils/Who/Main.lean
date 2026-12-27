-- SPDX-License-Identifier: Apache-2.0
/- who [-q|--count] [--] [FILE] lists login sessions, or their names and total count. -/
import Lutils.Shared.Posix
import Lutils.Shared.Sessions

namespace Lutils

open Posix

private def whoOptionError (message : String) : IO Unit :=
  invalid s!"{message}\nTry 'who --help' for more information."

def runWho : Applet := command "who [-q|--count] [--] [FILE]" fun args => do
  let (before, after) := splitDoubleDash args
  let mut count := false
  let mut files : List String := []
  for arg in before do
    if arg == "-" || !arg.startsWith "-" then
      files := arg :: files
    else if arg == "--count" then
      count := true
    else if arg.startsWith "--count=" then
      whoOptionError "option '--count' doesn't allow an argument"
    else if arg.startsWith "--" then
      whoOptionError s!"unrecognized option '{arg}'"
    else
      for c in arg.toList.drop 1 do
        if c != 'q' then whoOptionError s!"invalid option -- '{c}'"
        count := true
  let rows ← sessions (files.reverse ++ after) false
  if !count then
    for line in rows do IO.println line
  else
    let names := rows.map fun row => ((row.splitOn "\t").headD "").trimAsciiEnd.copy
    IO.println (" ".intercalate names)
    IO.println s!"# users={names.length}"

/-- Standalone entry point for `who`. -/
abbrev WhoApplet := AppletTag "who" runWho

end Lutils
