-- SPDX-License-Identifier: Apache-2.0
import Lutils.Grep.Regex

namespace Lutils


private def csplitOffset (data : ByteArray) (pattern : String) : IO Nat := do
  let test ← if let some n := pattern.toNat? then
      pure (fun (num : Nat) (_ : ByteArray) => num == n)
    else if pattern.length >= 2 && pattern.startsWith "/" && pattern.endsWith "/" then
      let re := ((pattern.drop 1).dropEnd 1).copy
      match grepCompileRegex false re.toUTF8 with
      | .ok compiled => pure (fun (_ : Nat) (line : ByteArray) => compiled.matches line)
      | .error msg => throw (IO.userError msg)
    else throw (IO.userError "expected line number or /pattern/")
  let mut start := 0
  let mut lineNo := 1
  for h : i in [:data.size] do
    if data[i]'h.2.1 != 10 then continue
    if test lineNo (data.extract start i) then return start
    lineNo := lineNo + 1
    start := i + 1
  if start < data.size && test lineNo (data.extract start data.size) then return start
  throw (IO.userError "split point not found")

/-- Split before the first selected line, preserving the original bytes. -/
def runCsplit : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "csplit FILE LINE|/PATTERN/" args then return code
  let [file, pattern] := args | do
    reportError prog "expected FILE PATTERN"
    return exitFail
  try
    if file.startsWith "-" && file != "-" then throw (IO.userError "unsupported option")
    let data ← readOperandBytes file
    let boundary ← csplitOffset data pattern
    let first ← IO.FS.Handle.mk "xx00" .writeNew
    let second ← IO.FS.Handle.mk "xx01" .writeNew
    first.write (data.extract 0 boundary)
    first.flush
    second.write (data.extract boundary data.size)
    second.flush
    IO.println boundary
    IO.println (data.size - boundary)
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `csplit`. -/
abbrev CsplitApplet := AppletTag "csplit" runCsplit

end Lutils
