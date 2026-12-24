import Lutils.Shared.Common

namespace Lutils


private def splitWrite (stem : String) (index : Nat) (bytes : ByteArray) : IO Unit := do
  if index >= 26 * 26 then throw (IO.userError "output suffixes exhausted")
  let name := (stem.push (Char.ofNat (97 + index / 26))).push (Char.ofNat (97 + index % 26))
  let out ← IO.FS.Handle.mk name .writeNew
  out.write bytes
  out.flush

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
    let data ← readOperandBytes (files.headD "-")
    let mut start := 0
    let mut index := 0
    let mut used := 0
    for h : i in [:data.size] do
      if !lines || data[i]'h.2.1 == 10 then used := used + 1
      if used == count then
        splitWrite stem index (data.extract start (i + 1))
        start := i + 1
        index := index + 1
        used := 0
    if start < data.size then splitWrite stem index (data.extract start data.size)
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Multicall registration for `split`. -/
abbrev SplitApplet := AppletTag "split" runSplit

end Lutils
