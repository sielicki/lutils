-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ascii
import Lutils.Shared.Common
import Lutils.Shared.ExecStatus

namespace Lutils

/-- Match the BusyBox envdir read limit before decoding or trimming the first line. -/
private def maxEnvdirValueBytes : USize := 255

/-- An empty first line sets an empty value. Only an empty file unsets it. -/
private def decodeEnvdirValue (bytes : ByteArray) : Except String (Option String) := do
  if bytes.isEmpty then return none
  let line := bytes.toList.takeWhile (· != Ascii.Control.lf.byte)
  if line.contains Ascii.Control.nul.byte then throw "NUL"
  let some value := String.fromUTF8? (ByteArray.mk line.toArray) | throw "invalid UTF-8"
  return some (value.dropEndWhile isAsciiSpace).copy

#guard (decodeEnvdirValue ByteArray.empty).toOption == some none
#guard (decodeEnvdirValue "\nignored".toUTF8).toOption == some (some "")
#guard (decodeEnvdirValue " x \t\n\x00".toUTF8).toOption == some (some " x")
#guard (decodeEnvdirValue "bad\x00input".toUTF8).toOption.isNone
#guard (decodeEnvdirValue ⟨#[0xc3]⟩).toOption.isNone

private def envdirValue (path : System.FilePath) : IO (Option String) := do
  if (← path.metadata).type != .file then
    throw (IO.userError s!"expected a regular file: {path}")
  let input ← IO.FS.Handle.mk path .read
  match decodeEnvdirValue (← input.read maxEnvdirValueBytes) with
  | .ok value => return value
  | .error reason => throw (IO.userError s!"{reason} in {path}")

/-- Apply environment changes only when spawning the requested child. -/
def launchWithEnvdir (prog : String) (directory : Option String) (newSession : Bool)
    (cmd : String) (argv : List String) : IO UInt32 := do
  let mut env : Array (String × Option String) := #[]
  if let some dir := directory then
    try
      for entry in ← (System.FilePath.mk dir).readDir do
        if entry.fileName.startsWith "." then continue
        if entry.fileName.contains '=' then throw (IO.userError "invalid environment variable name")
        env := env.push (entry.fileName, ← envdirValue entry.path)
    catch e =>
      reportFileError prog dir e
      return exitFail
  try
    let child ← IO.Process.spawn { cmd, args := argv.toArray, env, setsid := newSession }
    child.wait
  catch e =>
    reportFileError prog cmd e
    return ExecStatus.ofError e

end Lutils
