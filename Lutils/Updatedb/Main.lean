-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.CopyFile
import Lutils.Shared.Walk

namespace Lutils

-- A restrictive umask can remove owner access. Avoid an unnecessary chmod
-- when exclusive creation already gave the index its intended permissions.
private def indexModeChange (mode : Nat) : Option UInt32 :=
  if mode &&& 0o777 == 0o600 then none else some 0o600

#guard indexModeChange 0o100600 == none
#guard indexModeChange 0o100000 == some 0o600
#guard indexModeChange 0o100400 == some 0o600

private def writeIndex (path : String) (entries : ByteArray) : IO Unit := do
  let some fd ← CopyFile.create path | throw (IO.userError "File exists")
  Descriptor.withFd fd (checkClose := true) fun output => do
    let info := (← FileStat.fstat output).info
    if let some mode := indexModeChange info.mode then CopyFile.setMode output mode
    CopyFile.writeChunk output entries

private def updatedbPaths (args : List String) : Option (String × String) := do
  let rootArg := takePath "-U" "--database-root"
  let outputArg := takePath "-o" "--output"
  if let some (root, rest) := rootArg args then
    let some (db, []) := outputArg rest | none
    return (root, db)
  else
    let (db, rest) ← outputArg args
    let some (root, []) := rootArg rest | none
    return (root, db)
where
  takePath (short long : String) (args : List String) : Option (String × List String) := do
    let arg :: rest := args | none
    let joined := long ++ "="
    if arg.startsWith joined then
      let path := (arg.drop joined.length).copy
      if path.isEmpty then none else some (path, rest)
    else if arg.startsWith short && arg != short then
      some ((arg.drop short.length).copy, rest)
    else
      let path :: tail := rest | none
      if (arg == short || arg == long) && !path.isEmpty then some (path, tail) else none

/-- `updatedb -U ROOT -o NEW_DATABASE` builds a private NUL-delimited index for locate.
Accept either order, attached short arguments and long options with a space or `=`. -/
def runUpdatedb : Applet := fun prog args => do
  let usage := "updatedb (-U ROOT | --database-root=ROOT) (-o NEW_DATABASE | --output=NEW_DATABASE)"
  if let some code ← handleMetaFlags prog usage args then return code
  let some (root, db) := updatedbPaths args | do
    reportError prog "expected -U ROOT -o NEW_DATABASE"
    return exitFail
  try
    let entries ← IO.mkRef ByteArray.empty
    walkEntries (← IO.FS.realPath root) fun p _ =>
      entries.modify fun data => (data.fastAppend p.toString.toUTF8).push 0
    writeIndex db (← entries.get)
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `updatedb`. -/
abbrev UpdatedbApplet := AppletTag "updatedb" runUpdatedb

end Lutils
