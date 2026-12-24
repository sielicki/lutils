import Lutils.Shared.Common

namespace Lutils


/-- Search a local, NUL-delimited lutils index by literal substring. -/
def runLocate : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "locate -d DATABASE TEXT" args then return code
  let ["-d", db, needle] := args | do
    reportError prog "expected -d DATABASE TEXT"
    return exitFail
  try
    let data ← IO.FS.readFile db
    if !data.isEmpty && !data.endsWith "\x00" then
      throw (IO.userError "expected a NUL-delimited path list")
    let mut found := false
    for path in data.splitOn "\x00" do
      if !path.isEmpty && path.contains needle then
        IO.println path
        found := true
    return if found then exitOk else exitFail
  catch e =>
    reportFileError prog db e
    return exitFail

/-- Multicall registration for `locate`. -/
abbrev LocateApplet := AppletTag "locate" runLocate

end Lutils
