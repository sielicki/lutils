/- who [-q|--count] [FILE] lists login sessions, or their names and total count. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runWho : Applet := command "who [-q|--count] [FILE]" fun args => do
  let (before, after) := splitDoubleDash args
  let (flags, files) := before.partition fun arg => arg == "-q" || arg == "--count"
  if files.any (fun arg => arg.startsWith "-" && arg != "-") then invalid "unsupported option"
  let rows ← sessions (files ++ after) false
  if flags.isEmpty then
    for line in rows do IO.println line
  else
    let names := rows.map fun row => ((row.splitOn "\t").headD "").trimAsciiEnd.copy
    IO.println (" ".intercalate names)
    IO.println s!"# users={names.length}"

/-- Multicall registration for `who`. -/
abbrev WhoApplet := AppletTag "who" runWho

end Lutils
