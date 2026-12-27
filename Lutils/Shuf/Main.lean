-- SPDX-License-Identifier: Apache-2.0
/- shuf utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

/-- Keep the terminator with each record, adding one to an unterminated final record. -/
private def shufRecords (data : ByteArray) (term : UInt8) : Array ByteArray := Id.run do
  let mut records : Array ByteArray := #[]
  let mut start := 0
  for h : i in [:data.size] do
    if data[i]'h.2.1 == term then
      records := records.push (data.extract start (i + 1))
      start := i + 1
  if start < data.size then
    records := records.push ((data.extract start data.size).push term)
  return records

/-- Sample records without replacement from a file, stdin or echo arguments.
Use `-z` or `--zero-terminated` to delimit records with NUL instead of newline. -/
def runShuf : Applet := TextApplet.run "shuf [-z] [-n COUNT] [FILE | -e [ARG]...]" fun args => do
  let opts ← TextApplet.parse args ["-e", "--echo", "-z", "--zero-terminated"] ["-n", "--head-count"]
  let term : UInt8 := if opts.has "-z" || opts.has "--zero-terminated" then 0 else 10
  let mut lines ← if opts.has "-e" || opts.has "--echo" then
      pure (opts.operands.toArray.map fun arg => arg.toUTF8.push term)
    else do
      if opts.operands.length > 1 then throw (IO.userError "extra operand")
      pure (shufRecords (← readOperandBytes (opts.operands.headD "-")) term)
  let n ← TextApplet.natural (opts.get "-n" (opts.get "--head-count" (toString lines.size)))
  for i in [:min n lines.size] do
    let j ← IO.rand i (lines.size - 1)
    lines := lines.swapIfInBounds i j
    if h : i < lines.size then writeStdout lines[i]
  return exitOk

/-- Standalone entry point for `shuf`. -/
abbrev ShufApplet := AppletTag "shuf" runShuf

end Lutils
