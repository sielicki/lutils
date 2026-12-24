import Lutils.Shared.Walk

namespace Lutils


/-- Build a user-selected, NUL-delimited index for the companion locate command. -/
def runUpdatedb : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "updatedb -U ROOT -o NEW_DATABASE" args then return code
  let [rootOpt, root, outputOpt, db] := args | do
    reportError prog "expected -U ROOT -o NEW_DATABASE"
    return exitFail
  if !["-U", "--database-root"].contains rootOpt || !["-o", "--output"].contains outputOpt then
    reportError prog "expected -U ROOT -o NEW_DATABASE"
    return exitFail
  try
    let entries ← IO.mkRef ByteArray.empty
    walkEntries (← IO.FS.realPath root) fun p _ =>
      entries.modify fun data => (data.fastAppend p.toString.toUTF8).push 0
    let out ← IO.FS.Handle.mk db .writeNew
    IO.setAccessRights db { user := { read := true, write := true } }
    out.write (← entries.get)
    out.flush
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Multicall registration for `updatedb`. -/
abbrev UpdatedbApplet := AppletTag "updatedb" runUpdatedb

end Lutils
