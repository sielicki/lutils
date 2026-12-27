-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

/-- Keep the original line terminators, including an incomplete final line. -/
private def edLines (bytes : ByteArray) : Array ByteArray := Id.run do
  let mut lines := #[]
  let mut start := 0
  for i in [:bytes.size] do
    if bytes[i]! == 10 then
      lines := lines.push (bytes.extract start (i + 1))
      start := i + 1
  if start < bytes.size then lines := lines.push (bytes.extract start bytes.size)
  return lines

private def edAddress (raw : String) (current total fallback : Nat) : IO Nat := do
  match raw.trimAscii.copy with
  | "" => return fallback
  | "." => return current
  | "$" => return total
  | n => TextApplet.natural n

private def edRange (raw : String) (current total : Nat) : IO (Nat × Nat) := do
  match raw.splitOn "," with
  | [addr] =>
    let n ← edAddress addr current total current
    return (n, n)
  | [a, b] =>
    return (← edAddress a current total 1, ← edAddress b current total total)
  | _ => throw (IO.userError "invalid address range")

private def edInput (input : IO.FS.Stream) : IO (Array ByteArray) := do
  let mut added := #[]
  let mut line := ByteArray.empty
  repeat
    let some byte := (← input.read 1)[0]? | throw (IO.userError "unterminated input")
    line := line.push byte
    if byte == 10 then
      if line == ".\n".toUTF8 then break
      added := added.push line
      line := ByteArray.empty
  return added

/-- Noninteractive editing is confined to the buffer. Print writes selected
lines to stdout and no command overwrites the input file. -/
def runEd : Applet := TextApplet.run "ed [-s] [FILE]" fun args => do
  let opts ← TextApplet.parse args ["-s"] []
  if opts.operands.length > 1 then throw (IO.userError "too many files")
  let mut lines : Array ByteArray := #[]
  if let [file] := opts.operands then
    let bytes ← IO.FS.readBinFile file
    lines := edLines bytes
    if !opts.has "-s" then IO.println bytes.size
  let mut current := lines.size
  let input ← IO.getStdin
  let stdout ← IO.getStdout
  repeat
    let line ← input.getLine
    if line.isEmpty then break
    let text := line.trimAscii.copy
    if text == "q" then break
    let (address, action) := text.toList.span (fun c =>
      c.isDigit || c == ',' || c == '$' || c == '.' || isAsciiSpace c)
    let verb := String.ofList action
    let (first, stop) ← edRange (String.ofList address) current lines.size
    if first > stop || stop > lines.size then throw (IO.userError "invalid address range")
    if verb == "=" then
      IO.println first
    else if verb == "p" || verb.isEmpty then
      let start := if verb.isEmpty then (if address.isEmpty then current + 1 else stop) else first
      let finish := if verb.isEmpty then start else stop
      if start == 0 || finish > lines.size then throw (IO.userError "invalid print range")
      for i in [start - 1:finish] do stdout.write lines[i]!
      current := finish
    else if ["a", "i", "c", "d"].contains verb then
      let emptyInsert := verb == "i" && address.isEmpty && lines.isEmpty
      if first == 0 && verb != "a" && !emptyInsert then throw (IO.userError "invalid address")
      if first != stop && (verb == "a" || verb == "i") then throw (IO.userError "expected one address")
      let before := if verb == "a" then first else first - 1
      let after := if verb == "d" || verb == "c" then stop else before
      let added ← if verb == "d" then pure #[] else edInput input
      lines := lines.extract 0 before ++ added ++ lines.extract after lines.size
      current := if added.isEmpty then min (before + 1) lines.size else before + added.size
    else
      throw (IO.userError "unsupported command")
    stdout.flush
  return exitOk

abbrev EdApplet := AppletTag "ed" runEd

end Lutils
