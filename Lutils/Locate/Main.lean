-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils

private def parseLocateArgs (args : List String) (db : Option String := none)
    (term : String := "\n") : Option (String × String × String) :=
  match args, db with
  | "-0" :: rest, _ | "--null" :: rest, _ => parseLocateArgs rest db "\x00"
  | "-d" :: path :: rest, none | "--database" :: path :: rest, none =>
      if path.isEmpty then none else parseLocateArgs rest (some path) term
  | arg :: rest, none =>
      let long := "--database="
      if arg.startsWith long && arg != long then
        parseLocateArgs rest (some (arg.drop long.length).copy) term
      else if arg.startsWith "-d" && arg != "-d" then
        parseLocateArgs rest (some (arg.drop 2).copy) term
      else none
  | ["--", needle], some path => some (path, needle, term)
  | [needle], some path =>
      if needle.startsWith "-" && needle != "-" then none else some (path, needle, term)
  | _, _ => none

/-- Search a private NUL-delimited lutils updatedb index by literal substring.
Use `-0` to terminate matches with NUL. -/
def runLocate : Applet := fun prog args => do
  let operands := "[-0|--null] (-d DATABASE | --database=DATABASE) [--] TEXT"
  let usage := s!"locate {operands}\nSearch a private NUL-delimited lutils updatedb index."
  if let some code ← handleMetaFlags prog usage args then return code
  let some (db, needle, term) := parseLocateArgs args | do
    reportError prog s!"expected {operands}"
    return exitFail
  let data ← try IO.FS.readFile db catch e =>
    -- plocate reports database open errors with the path as the diagnostic prefix.
    reportError db (describeError e)
    return exitFail
  try
    if !data.isEmpty && !data.endsWith "\x00" then
      throw (IO.userError "expected a NUL-delimited path list")
    let mut found := false
    for path in data.splitOn "\x00" do
      if !path.isEmpty && path.contains needle then
        putStr (path ++ term)
        found := true
    return if found then exitOk else exitFail
  catch e =>
    reportFileError prog db e
    return exitFail

/-- Standalone entry point for `locate`. -/
abbrev LocateApplet := AppletTag "locate" runLocate

end Lutils
