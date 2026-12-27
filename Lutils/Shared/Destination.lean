-- SPDX-License-Identifier: Apache-2.0
/- Common operand and target directory handling for cp, mv and ln. -/
import Lutils.Shared.Path

namespace Lutils

open System (FilePath)

structure DestinationArgs where
  flags : List String
  files : List String
  targetDir : Option String
  exactName : Bool

/-- Split short clusters up to -t, which consumes the rest of its cluster
or the next argument, even if that argument starts with a dash. -/
def parseDestinationArgs (args : List String) : Except String DestinationArgs := do
  let mut flags : List String := []
  let mut files : List String := []
  let mut targetDir : Option String := none
  let mut exactName := false
  let mut needDir := false
  let mut positional := false
  for arg in args do
    if needDir then
      targetDir := some arg
      needDir := false
    else if positional || !arg.startsWith "-" || arg == "-" then
      files := arg :: files
    else if arg == "--" then
      positional := true
    else if arg == "--no-target-directory" then
      exactName := true
    else if arg == "--target-directory" || arg.startsWith "--target-directory=" then
      if targetDir.isSome then throw "multiple target directories specified"
      if arg == "--target-directory" then needDir := true
      else targetDir := some (arg.drop "--target-directory=".length).copy
    else if arg.startsWith "--" then
      flags := arg :: flags
    else
      let (options, tail) := (arg.toList.drop 1).span (· != 't')
      for option in options do
        if option == 'T' then exactName := true
        else flags := ("-" ++ String.singleton option) :: flags
      if let 't' :: value := tail then
        if targetDir.isSome then throw "multiple target directories specified"
        if value.isEmpty then needDir := true
        else targetDir := some (String.ofList value)
  if needDir then throw "missing argument for target directory"
  if exactName && targetDir.isSome then
    throw "cannot combine --target-directory and --no-target-directory"
  return ⟨flags.reverse, files.reverse, targetDir, exactName⟩

/-- Resolve the directory choice once before touching any source. -/
def DestinationArgs.forSources (args : DestinationArgs) (prog : String)
    (act : FilePath → FilePath → IO UInt32) : IO UInt32 := do
  let reversed := args.files.reverse
  let operands := match args.targetDir with
    | some dir => dir :: reversed
    | none => reversed
  let dst :: sources := operands | do
    reportError prog "missing file operand"
    IO.eprintln s!"Usage: {prog} [OPTION]... SOURCE... DEST"
    return exitFail
  if sources.isEmpty then
    reportError prog (if args.targetDir.isSome then "missing file operand"
                      else s!"missing destination file operand after '{dst}'")
    return exitFail
  if args.exactName && sources.length > 1 then
    reportError prog "extra operand with --no-target-directory"
    return exitFail
  let dest : FilePath := dst
  let asDir ← if args.exactName then pure false else dest.isDir
  if !asDir && (args.targetDir.isSome || sources.length > 1) then
    reportError prog s!"target '{dst}' is not a directory"
    return exitFail
  let mut status := exitOk
  for src in sources.reverse do
    let path := if asDir then dest / baseNameOf src else dest
    if (← act src path) != exitOk then status := exitFail
  return status

end Lutils
