/- Usage: diff [-i|--ignore-case] [-b] [-q|--brief] [-u] [--label NAME]... FILE1 FILE2 -/
import Lutils.Shared.TextApplet

namespace Lutils

private def diffRange (base n : Nat) : String :=
  if n == 0 then toString base
  else if n == 1 then toString (base + 1)
  else s!"{base + 1},{base + n}"

private def unifiedRange (n : Nat) : String :=
  if n == 0 then "0,0" else if n == 1 then "1" else s!"1,{n}"

/-- Compare normalized lines while keeping their original spelling for output. -/
private def diffKeys (lines : Array String) (ignoreCase ignoreSpace : Bool) : Array String :=
  let keys := if ignoreCase then lines.map String.toLower else lines
  if ignoreSpace then keys.map (fun line => " ".intercalate (wordsOf line)) else keys

private def diffBounds (left right : Array String) : Nat × Nat := Id.run do
  let mut beginAt := 0
  let limit := min left.size right.size
  while beginAt < limit && left[beginAt]? == right[beginAt]? do
    beginAt := beginAt + 1
  let mut shared := 0
  while beginAt + shared < limit &&
      left[left.size - 1 - shared]? == right[right.size - 1 - shared]? do
    shared := shared + 1
  return (beginAt, shared)

/-- One replacement region bounded by the longest common prefix and suffix. -/
private def diffText (left right : Array String) (beginAt shared : Nat) (unified : Bool) : IO Unit := do
  let removed := left.size - beginAt - shared
  let added := right.size - beginAt - shared
  if unified then
    putStr s!"@@ -{unifiedRange left.size} +{unifiedRange right.size} @@\n"
    for line in left.extract 0 beginAt do putStr (" " ++ line)
  else
    let kind := if removed == 0 then "a" else if added == 0 then "d" else "c"
    putStr (diffRange beginAt removed ++ kind ++ diffRange beginAt added ++ "\n")
  for line in left.extract beginAt (beginAt + removed) do
    putStr ((if unified then "-" else "< ") ++ line)
  if !unified && removed > 0 && added > 0 then putStr "---\n"
  for line in right.extract beginAt (beginAt + added) do
    putStr ((if unified then "+" else "> ") ++ line)
  if unified then
    for line in left.extract (left.size - shared) left.size do putStr (" " ++ line)

private def diffLines (text : String) : Array String := Id.run do
  let (lines, terminated) := linesOf text
  let n := lines.length
  let mut result := #[]
  for (line, i) in lines.zipIdx do
    let ending := if terminated || i + 1 < n then "\n" else "\n\\ No newline at end of file\n"
    result := result.push (line ++ ending)
  return result

def runDiff : Applet := fun prog args => do
  try
    let opts ← TextApplet.parse args ["-u", "-q", "-b", "--brief", "-i", "--ignore-case"] ["--label"]
    let [a, b] := opts.operands | throw (IO.userError "expected two files")
    let left := diffLines (← readOperandText a)
    let right := diffLines (← readOperandText b)
    let ignoreCase := opts.has "-i" || opts.has "--ignore-case"
    let leftKeys := diffKeys left ignoreCase (opts.has "-b")
    let rightKeys := diffKeys right ignoreCase (opts.has "-b")
    if leftKeys == rightKeys then return exitOk
    if opts.has "-q" || opts.has "--brief" then
      putStr s!"Files {a} and {b} differ\n"
    else
      if opts.has "-u" then
        let labels := opts.options.reverse.map Prod.snd
        let original := (labels[0]?).getD a
        let revised := (labels[1]?).getD b
        putStr s!"--- {original}\n+++ {revised}\n"
      let (beginAt, shared) := diffBounds leftKeys rightKeys
      diffText left right beginAt shared (opts.has "-u")
    return exitFail
  catch e =>
    reportError prog (describeError e)
    return exitUsage

/-- Multicall registration for `diff`. -/
abbrev DiffApplet := AppletTag "diff" runDiff

end Lutils
