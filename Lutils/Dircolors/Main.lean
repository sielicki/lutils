/- dircolors utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

private def colorDefaults :=
  "DIR 01;34\nLINK 01;36\nFIFO 40;33\nSOCK 01;35\nEXEC 01;32\n"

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
  let mut value := ""
  for line in (linesOf source).1 do
    let fields := wordsOf ((line.splitOn "#").headD "")
    if fields.isEmpty then continue
    let [kind, spec] := fields | throw (IO.userError "expected a keyword and color")
    let some key := colorKey kind | throw (IO.userError s!"unsupported keyword: {kind}")
    unless key.toList.all (fun c => c.isAlphanum || ".*_-".toList.contains c) &&
           spec.toList.all (fun c => c.isDigit || c == ';') do
      throw (IO.userError "invalid color rule")
    value := value ++ key ++ "=" ++ spec ++ ":"
  if opts.has "-c" || opts.has "--csh" then putStr s!"setenv LS_COLORS '{value}'\n"
  else putStr s!"LS_COLORS='{value}';\nexport LS_COLORS\n"
  return exitOk

/-- Multicall registration for `dircolors`. -/
abbrev DircolorsApplet := AppletTag "dircolors" runDircolors

end Lutils
