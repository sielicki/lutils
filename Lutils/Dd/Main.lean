-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils


private def ddNat (arg : String) : IO Nat := do
  let some n := (arg.dropWhile (· != '=') |>.drop 1).copy.toNat?
    | throw (IO.userError s!"invalid count '{arg}'")
  return n

/-- Fixed-size records with optional input/output files, input skip and record limit. -/
def runDd : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "dd [if=FILE] [of=NEW_FILE] [bs=N] [skip=N] [count=N] [status=none]" args then
    return code
  let mut src := "-"
  let mut dest := none
  let mut size := 512
  let mut toSkip := 0
  let mut limit : Option Nat := none
  let mut quiet := false
  try
    for arg in args do
      if arg.startsWith "if=" then src := (arg.drop 3).copy
      else if arg.startsWith "of=" then dest := some (arg.drop 3).copy
      else if arg.startsWith "bs=" then size ← ddNat arg
      else if arg.startsWith "skip=" then
        toSkip ← ddNat arg
        if toSkip >= UInt64.size then throw (IO.userError s!"invalid count '{arg}'")
      else if arg.startsWith "count=" then limit := some (← ddNat arg)
      else if arg == "status=none" then quiet := true
      else throw (IO.userError s!"unsupported operand '{arg}'")
    unless size > 0 && size <= 16777216 do throw (IO.userError "block size must be 1 to 16777216")
    let input ← if src == "-" then IO.getStdin
      else IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk src .read
    let output ← match dest with
      | none => IO.getStdout
      | some file => IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk file .writeNew
    let mut full := 0
    let mut short := 0
    let mut total := 0
    while toSkip != 0 || limit != some (full + short) do
      let block ← input.read size.toUSize
      if block.isEmpty then break
      -- Discard one input record at a time, including short reads on pipes.
      if toSkip != 0 then
        toSkip := toSkip - 1
        continue
      output.write block
      if block.size == size then full := full + 1 else short := short + 1
      total := total + block.size
    output.flush
    unless quiet do
      IO.eprintln s!"{full}+{short} records in"
      IO.eprintln s!"{full}+{short} records out"
      IO.eprintln s!"{total} bytes copied"
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `dd`. -/
abbrev DdApplet := AppletTag "dd" runDd

end Lutils
