-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils

private def envdirValue (path : System.FilePath) : IO (Option String) := do
  if (← path.metadata).type != .file then
    throw (IO.userError s!"expected a regular file: {path}")
  let input ← IO.FS.Handle.mk path .read
  let bytes ← input.read 255
  if bytes.isEmpty then return none
  -- An empty first line means an empty value. Only an empty file unsets it.
  let line := bytes.toList.takeWhile (· != 10)
  if line.contains 0 then throw (IO.userError s!"NUL in {path}")
  let some value := String.fromUTF8? (ByteArray.mk line.toArray)
    | throw (IO.userError s!"invalid UTF-8 in {path}")
  return some (value.dropEndWhile isAsciiSpace).copy

def runEnvdir : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "envdir DIR COMMAND [ARG]..." (args.take 1) then
    return code
  let dir :: cmd :: argv := args | do
    reportError prog "expected a directory and a command"
    return exitFail
  let mut env : Array (String × Option String) := #[]
  try
    for entry in ← (System.FilePath.mk dir).readDir do
      if entry.fileName.startsWith "." then continue
      if entry.fileName.contains '=' then throw (IO.userError "invalid environment variable name")
      env := env.push (entry.fileName, ← envdirValue entry.path)
  catch e =>
    reportFileError prog dir e
    return exitFail
  try
    let child ← IO.Process.spawn { cmd, args := argv.toArray, env }
    child.wait
  catch e =>
    reportFileError prog cmd e
    if let .noFileOrDirectory .. := e then return 127
    return 126

abbrev EnvdirApplet := AppletTag "envdir" runEnvdir

end Lutils
