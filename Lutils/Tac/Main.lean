-- SPDX-License-Identifier: Apache-2.0
/- Tac utility implementation. -/
import Lutils.Shared.Common

namespace Lutils

/-- Reverse records without decoding their bytes. A newline belongs to the
record on its left, so a trailing newline never starts another record. -/
def reverseNewlineRecords (input : ByteArray) : ByteArray := Id.run do
  let mut out := ByteArray.emptyWithCapacity input.size
  let mut stop := input.size
  for h : i in [1:input.size] do
    let start := input.size - i
    have hi : start - 1 < input.size := by
      have bound : i < input.size := h.upper
      omega
    if input[start - 1] == 10 then
      out := input.copySlice start out out.size (stop - start) false
      stop := start
  return input.copySlice 0 out out.size stop false

/-- `tac [FILE]...`: print each file with its lines reversed. -/
def runTac : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "tac [FILE]..." args then return code
  let (before, positional) := splitDoubleDash args
  let mut filesRev : List String := []
  for a in before do
    if a.startsWith "-" && a.length > 1 then
      reportError prog s!"invalid option -- '{a}'"
      return exitFail
    else
      filesRev := a :: filesRev
  let files := filesRev.reverse ++ positional
  let mut status := exitOk
  for file in operandsOrStdin files do
    try
      writeStdout (reverseNewlineRecords (← readOperandBytes file))
    catch e =>
      if isBrokenPipe e then return exitOk
      reportFileError prog file e
      status := exitFail
  return status

/-- Standalone entry point for `tac`. -/
abbrev TacApplet := AppletTag "tac" runTac

end Lutils
