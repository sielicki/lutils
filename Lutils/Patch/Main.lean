-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

private def patchLines (bytes : ByteArray) : IO (List String) := do
  if bytes.isEmpty then return []
  let some text := String.fromUTF8? bytes | throw (IO.userError "expected UTF-8 text")
  unless text.endsWith "\n" && !text.contains '\x00' do
    throw (IO.userError "expected newline-terminated text")
  return (text.dropEnd 1).copy.splitOn "\n"

/-- A nonempty hunk starts on its numbered line. A zero-length hunk
describes the gap after that line. Both become zero-based offsets. -/
private def patchRange (raw sign : String) : IO (Nat × Nat) := do
  unless raw.startsWith sign do throw (IO.userError "invalid hunk range")
  let (line, count) ← match (raw.drop 1).copy.splitOn "," with
    | [n] => pure (n, 1)
    | [n, len] => do pure (n, ← TextApplet.natural len)
    | _ => throw (IO.userError "invalid hunk range")
  let start ← TextApplet.natural line
  if start == 0 && count != 0 then throw (IO.userError "invalid hunk start")
  return (if count == 0 then start else start - 1, count)

/-- Walk source and result positions together to reject overlaps, invalid
counts, and mismatches without creating a temporary or output file. -/
private def checkHunks (source : Array String) (hunks : List String) : IO Unit := do
  if hunks.isEmpty then throw (IO.userError "missing hunk")
  let mut rest := hunks
  let mut oldPos := 0
  let mut newPos := 0
  while !rest.isEmpty do
    let header :: body := rest | break
    let "@@" :: a :: b :: "@@" :: _ := wordsOf header
      | throw (IO.userError "invalid hunk header")
    let (oldStart, oldCount) ← patchRange a "-"
    let (newStart, newCount) ← patchRange b "+"
    if oldStart < oldPos || oldStart + oldCount > source.size ||
        newPos + (oldStart - oldPos) != newStart then
      throw (IO.userError "inconsistent hunk positions")
    oldPos := oldStart
    newPos := newStart
    rest := body
    let mut changed := false
    while oldPos < oldStart + oldCount || newPos < newStart + newCount do
      let row :: more := rest | throw (IO.userError "truncated hunk")
      rest := more
      let some kind := row.toList.head? | throw (IO.userError "missing hunk marker")
      unless [' ', '-', '+'].contains kind do throw (IO.userError "invalid hunk marker")
      if kind != ' ' then changed := true
      if kind != '+' then
        if oldPos >= oldStart + oldCount || source[oldPos]? != some (row.drop 1).copy then
          throw (IO.userError "source does not match hunk")
        oldPos := oldPos + 1
      if kind != '-' then
        if newPos >= newStart + newCount then throw (IO.userError "extra result line")
        newPos := newPos + 1
    unless changed do throw (IO.userError "empty change")

private def patchName (raw : String) (strip : Option Nat) : IO String := do
  let parts := raw.splitOn "/"
  if raw.startsWith "/" || parts.contains ".." then throw (IO.userError "unsafe patch path")
  let kept := parts.drop (strip.getD (parts.length - 1))
  if kept.isEmpty || kept.contains "" then throw (IO.userError "missing target path")
  let mut dir : System.FilePath := "."
  for part in kept.dropLast do
    dir := dir / part
    if (← dir.symlinkMetadata).type != .dir then throw (IO.userError "expected a directory")
  return "/".intercalate kept

def runPatch : Applet := TextApplet.run "patch --dry-run [-p N] [-i DIFF] [FILE [DIFF]]" fun args => do
  let opts ← TextApplet.parse args ["--dry-run"] ["-p", "-i"]
  unless opts.has "--dry-run" do throw (IO.userError "only --dry-run is supported")
  if opts.operands.length > 2 || (opts.operands.length == 2 && opts.options.any (fun p => p.1 == "-i")) then
    throw (IO.userError "too many operands")
  let strip ← if opts.options.any (fun p => p.1 == "-p") then
      some <$> TextApplet.natural (opts.get "-p" "")
    else pure none
  let diff := opts.get "-i" ((opts.operands[1]?).getD "-")
  let rows ← patchLines (← readOperandBytes diff)
  let oldHeader :: newHeader :: hunks := rows | throw (IO.userError "missing file headers")
  unless oldHeader.startsWith "--- " && newHeader.startsWith "+++ " do throw (IO.userError "expected unified diff")
  let fileName := fun (s : String) => ((s.drop 4).copy.splitOn "\t").headD ""
  let creating := fileName oldHeader == "/dev/null"
  if fileName oldHeader == "" || fileName newHeader == "" || fileName newHeader == "/dev/null" then
    throw (IO.userError "expected a named output file")
  let target ← match opts.operands.head? with
    | some path => pure path
    | none => patchName (fileName newHeader) strip
  let path : System.FilePath := target
  let mut source := #[]
  if creating then
    if ← path.pathExists then throw (IO.userError "target already exists")
  else
    unless (← path.symlinkMetadata).type == .file do throw (IO.userError "expected a regular file")
    source := (← patchLines (← IO.FS.readBinFile path)).toArray
  checkHunks source hunks
  IO.println ((if creating then "creating " else "patching file ") ++ target)
  return exitOk

abbrev PatchApplet := AppletTag "patch" runPatch

end Lutils
