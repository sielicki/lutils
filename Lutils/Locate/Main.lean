import Lutils.Shared.Common

namespace Lutils

private def parseLocateArgs : List String → Option (String × String × String)
  | ["-d", db, needle] => some (db, needle, "\n")
  | ["-0", "-d", db, needle] | ["--null", "-d", db, needle]
  | ["-d", db, "-0", needle] | ["-d", db, "--null", needle] => some (db, needle, "\x00")
  | _ => none

/-- `locate [-0|--null] -d DATABASE TEXT` searches a local NUL-delimited lutils
index by literal substring. Use `-0` to terminate matches with NUL. -/
def runLocate : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "locate [-0|--null] -d DATABASE TEXT" args then return code
  let some (db, needle, term) := parseLocateArgs args | do
    reportError prog "expected [-0|--null] -d DATABASE TEXT"
    return exitFail
  try
    let data ← IO.FS.readFile db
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

/-- Multicall registration for `locate`. -/
abbrev LocateApplet := AppletTag "locate" runLocate

end Lutils
