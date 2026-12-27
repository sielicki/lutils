-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils

private def splitOpen (stem : String) (index : Nat) : IO IO.FS.Handle := do
  if index >= 26 * 26 then throw (IO.userError "output suffixes exhausted")
  let name := (stem.push (Char.ofNat (97 + index / 26))).push (Char.ofNat (97 + index % 26))
  IO.FS.Handle.mk name .writeNew

/-- Exclusive end offset and bytes still needed for the current output file. -/
def splitByteSpan (size start remaining : Nat) : Nat × Nat :=
  let n := min remaining (size - start)
  (start + n, remaining - n)

/-- Each write advances within the chunk and exhausts the chunk or the file quota. -/
theorem splitByteSpan_spec (size start remaining : Nat) (inside : start < size)
    (positive : 0 < remaining) :
    let span := splitByteSpan size start remaining
    start < span.1 ∧ span.1 ≤ size ∧ span.1 - start + span.2 = remaining ∧
      (span.1 = size ∨ span.2 = 0) := by
  dsimp [splitByteSpan]
  omega

/-- A read boundary preserves the cut position and the remaining byte count. -/
theorem splitByteSpan_append (first second start remaining : Nat) (h : start ≤ first) :
    let a := splitByteSpan first start remaining
    let b := splitByteSpan second 0 a.2
    splitByteSpan (first + second) start remaining = (a.1 + b.1, b.2) := by
  simp only [splitByteSpan, Prod.mk.injEq]
  omega

/-- Return the end of this part in the chunk and the count still needed. -/
private def splitSpan (data : ByteArray) (start remaining : Nat) (lines : Bool) :
    Nat × Nat := Id.run do
  if !lines then return splitByteSpan data.size start remaining
  let mut left := remaining
  for h : i in [start:data.size] do
    if data[i] == 10 then
      left := left - 1
      if left == 0 then return (i + 1, 0)
  return (data.size, left)

#guard splitSpan (ByteArray.mk #[0, 10, 255, 97]) 1 2 false == (3, 0)
#guard splitSpan (ByteArray.mk #[0, 10, 255, 97]) 1 2 true == (4, 1)
#guard splitSpan (ByteArray.mk #[0, 10, 255, 97]) 2 2 false == (4, 0)
#guard splitSpan (ByteArray.mk #[0, 10, 255, 97]) 3 2 false == (4, 1)

/-- `split [-b N|--bytes=N|-l N|--lines=N] [FILE [PREFIX]]` creates new files
with two-letter suffixes. Long options also accept a separate count. -/
def runSplit : Applet := fun prog args => do
  let usage := "split [-b N|--bytes=N|-l N|--lines=N] [FILE [PREFIX]]"
  if let some code ← handleMetaFlags prog usage args then return code
  let (lines, raw, files) := match args with
    | "-b" :: n :: rest | "--bytes" :: n :: rest => (false, n, rest)
    | "-l" :: n :: rest | "--lines" :: n :: rest => (true, n, rest)
    | arg :: rest =>
      if arg.startsWith "--bytes=" then (false, (arg.drop "--bytes=".length).copy, rest)
      else if arg.startsWith "--lines=" then (true, (arg.drop "--lines=".length).copy, rest)
      else (true, "1000", args)
    | [] => (true, "1000", [])
  try
    let some count := raw.toNat? | throw (IO.userError "invalid split size")
    if count == 0 then throw (IO.userError "split size must be positive")
    if files.length > 2 || files.any (fun s => s.startsWith "-" && s != "-") then
      throw (IO.userError "expected [FILE [PREFIX]]")
    let stem := (files.drop 1).headD "x"
    let readChunk ← operandChunkReader (files.headD "-") .sixtyFourKiB
    let mut index := 0
    let mut remaining := count
    let mut current : Option IO.FS.Handle := none
    repeat
      let data ← readChunk
      if data.isEmpty then break
      let mut start := 0
      while start < data.size do
        let out ← match current with
          | some handle => pure handle
          | none => splitOpen stem index
        let (stop, left) := splitSpan data start remaining lines
        out.write (data.extract start stop)
        out.flush
        start := stop
        if left == 0 then
          current := none
          index := index + 1
          remaining := count
        else
          current := some out
          remaining := left
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `split`. -/
abbrev SplitApplet := AppletTag "split" runSplit

end Lutils
