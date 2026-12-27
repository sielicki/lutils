-- SPDX-License-Identifier: Apache-2.0
/- dircolors utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

private def colorDefaults :=
  "COLORTERM ?*\nTERM *color*\nTERM linux\nTERM xterm*\nTERM screen*\nTERM tmux*\nTERM rxvt*\n" ++
  "DIR 01;34\nLINK 01;36\nFIFO 40;33\nSOCK 01;35\nEXEC 01;32\n"

/-- Match * and ? without recursive backtracking. Each row records which
prefixes of the terminal name match the pattern consumed so far. -/
private def matchesTerminal (pattern name : String) : Bool := Id.run do
  if !pattern.contains '*' && !pattern.contains '?' then return pattern == name
  let chars := name.toList
  let mut row := #[true] ++ Array.replicate chars.length false
  for p in pattern.toList do
    let mut next := #[p == '*' && row[0]!]
    for c in chars do
      let i := next.size
      if p == '*' then
        next := next.push (row[i]! || next[i - 1]!)
      else
        next := next.push (row[i - 1]! && (p == '?' || p == c))
    row := next
  return row[chars.length]!

private def colorKey (s : String) : Option String :=
  match s with
  | "DIR" => some "di"
  | "LINK" => some "ln"
  | "FIFO" => some "pi"
  | "SOCK" => some "so"
  | "EXEC" => some "ex"
  | "NORMAL" => some "no"
  | "FILE" => some "fi"
  | "ORPHAN" => some "or"
  | _ =>
      if s.startsWith "." then some ("*" ++ s)
      else if s.startsWith "*" then some s else none

def runDircolors : Applet := TextApplet.run "dircolors [-b|-c|-p] [FILE]" fun args => do
  let opts ← TextApplet.parse args ["-p", "--print-database", "-b", "-c", "--sh", "--csh"] []
  if opts.has "-p" || opts.has "--print-database" then
    putStr colorDefaults
    return exitOk
  let source ← match opts.operands with
    | [] => pure colorDefaults
    | [file] => readOperandText file
    | _ => throw (IO.userError "extra operand")
  let term := (← IO.getEnv "TERM").getD ""
  let term := if term.isEmpty then "none" else term
  let colorTerm := (← IO.getEnv "COLORTERM").getD ""
  let mut active := true
  let mut selecting := false
  let mut value := ""
  for line in (linesOf source).1 do
    let fields := wordsOf ((line.splitOn "#").headD "")
    if fields.isEmpty then continue
    let [kind, spec] := fields | throw (IO.userError "expected a keyword and color")
    -- Adjacent selectors are alternatives. A selector after a rule starts a new section.
    let keyword := kind.toUpper
    if keyword == "TERM" || keyword == "COLORTERM" then
      let name := if keyword == "TERM" then term else colorTerm
      active := (selecting && active) || matchesTerminal spec name
      selecting := true
      continue
    selecting := false
    if !active then continue
    let some key := colorKey kind | throw (IO.userError s!"unsupported keyword: {kind}")
    unless key.toList.all (fun c => c.isAlphanum || ".*_-".toList.contains c) &&
           spec.toList.all (fun c => c.isDigit || c == ';') do
      throw (IO.userError "invalid color rule")
    value := value ++ key ++ "=" ++ spec ++ ":"
  if opts.has "-c" || opts.has "--csh" then putStr s!"setenv LS_COLORS '{value}'\n"
  else putStr s!"LS_COLORS='{value}';\nexport LS_COLORS\n"
  return exitOk

/-- Standalone entry point for `dircolors`. -/
abbrev DircolorsApplet := AppletTag "dircolors" runDircolors

end Lutils
