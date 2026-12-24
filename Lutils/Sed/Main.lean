/- sed utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

private inductive SedOp where
  | print
  | delete
  | replace (needle replacement : String) (all : Bool)

private structure SedCommand where
  first : Nat
  last : Option Nat
  op : SedOp

private def parseSed (script : String) : IO SedCommand := do
  let (address, rest) := script.toList.span (fun c => c.isDigit || c == ',')
  let (first, last) ← match (String.ofList address).splitOn "," with
    | [""] => pure (1, none)
    | [n] => do
        let i ← TextApplet.natural n
        pure (i, some i)
    | [m, n] => do
        let i ← TextApplet.natural m
        let j ← TextApplet.natural n
        pure (i, some (max i j))
    | _ => throw (IO.userError "invalid address")
  let op ← match rest with
    | ['p'] => pure SedOp.print
    | ['d'] => pure SedOp.delete
    | 's' :: delim :: body => do
        let [needle, replacement, flags] := (String.ofList body).splitOn (String.singleton delim)
          | throw (IO.userError "invalid substitution")
        if needle.isEmpty || (flags != "" && flags != "g") then
          throw (IO.userError "unsupported substitution")
        if needle.toList.any (fun c => ".^$*[\\".toList.contains c) ||
            replacement.contains '\\' then
          throw (IO.userError "expected a literal substitution")
        pure (SedOp.replace needle (replacement.replace "&" needle) (flags == "g"))
    | _ => throw (IO.userError "unsupported command")
  return ⟨first, last, op⟩

private def sedReplace (text needle replacement : String) (all : Bool) : String :=
  if all then text.replace needle replacement
  else match text.splitOn needle with
    | first :: second :: more => first ++ replacement ++ needle.intercalate (second :: more)
    | _ => text

def runSed : Applet := TextApplet.run "sed [-n] [-e SCRIPT] [FILE]..." fun args => do
  let opts ← TextApplet.parse args ["-n"] ["-e"]
  let (scripts, files) ← if opts.options.isEmpty then do
      let script :: files := opts.operands | throw (IO.userError "missing script")
      pure ([script], files)
    else pure (opts.options.reverse.map Prod.snd, opts.operands)
  let commands ← (scripts.flatMap (fun s => s.splitOn ";")).mapM parseSed
  let (lines, finalNl) := linesOf (← TextApplet.readText files)
  let mut output := #[]
  for (text, i) in lines.zipIdx do
    let mut line := text
    let mut deleted := false
    for command in commands do
      if i + 1 < command.first || command.last.any (fun n => i + 1 > n) then continue
      match command.op with
      | .delete =>
          deleted := true
          break
      | .print => output := output.push (line, i)
      | .replace needle replacement all => line := sedReplace line needle replacement all
    if !deleted && !opts.has "-n" then output := output.push (line, i)
  let terminated := finalNl || output.back?.any (fun entry => entry.2 + 1 < lines.length)
  putStr (unlinesOf (output.toList.map Prod.fst) terminated)
  return exitOk

/-- Multicall registration for `sed`. -/
abbrev SedApplet := AppletTag "sed" runSed

end Lutils
