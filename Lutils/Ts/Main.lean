-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.DateFormat

namespace Lutils

private def microseconds : IO Int := do
  return (← Std.Time.Timestamp.now).toNanosecondsSinceUnixEpoch.toInt / 1000

private def stampLine (us : Int) (fmt : String) : IO String := do
  let micros := padLeft 6 '0' (toString (us % 1000000))
  let frac := fmt.endsWith "%.S" || fmt.endsWith "%.s"
  let fmt := if frac then (fmt.dropEnd 3).copy ++ (if fmt.endsWith "S" then "%S" else "%s") else fmt
  let label ← formatDate (us / 1000000) (micros ++ "000") fmt
  return if frac then label ++ "." ++ micros else label

private def readTsLine (input : IO.FS.Stream) : IO ByteArray := do
  let mut line := ByteArray.empty
  repeat
    -- The underlying buffered fread can wait for the full request. Read one
    -- byte at a time so a live writer need only supply a single line.
    let chunk ← input.read 1
    let some byte := chunk[0]? | break
    line := line.push byte
    if byte == 10 then break
  return line

/-- Prefix lines with UTC, time since startup, or time since the previous line. -/
def runTs : Applet := TextApplet.run "ts [-is] [FORMAT]" fun args => do
  let opts ← TextApplet.parse args ["-i", "-s", "-is", "-si"] []
  let step := opts.has "-i" || opts.has "-si" || opts.has "-is"
  let relative := step || opts.has "-s"
  let fmt ← match opts.operands with
    | [] => pure (if relative then "%T" else "%b %d %T")
    | [format] => pure format
    | _ => throw (IO.userError "extra operand")
  let stdin ← IO.getStdin
  let mut base ← microseconds
  repeat
    let line ← readTsLine stdin
    if line.isEmpty then break
    let now ← microseconds
    let label ← stampLine (if relative then now - base else now) fmt
    if step then base := now
    writeStdout ((label ++ " ").toUTF8 ++ line)
  return exitOk

abbrev TsApplet := AppletTag "ts" runTs

end Lutils
