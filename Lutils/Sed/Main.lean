/-
Usage: sed [-n] SCRIPT [FILE]... or sed [-n] -e SCRIPT [-e SCRIPT]... [FILE]...
Supports p, d, literal s (optional g and p flags), and q with at most one numeric address.
-/
import Lutils.Shared.TextApplet

namespace Lutils

private inductive SedOp where
  | print
  | delete
  | quit
  | replace (needle replacement : String) (all printOnMatch : Bool)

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
    | ['q'] => do
        if address.contains ',' then throw (IO.userError "q accepts only one address")
        pure SedOp.quit
    | 's' :: delim :: body => do
        let [needle, replacement, flags] := (String.ofList body).splitOn (String.singleton delim)
          | throw (IO.userError "invalid substitution")
        if needle.isEmpty || !["", "g", "p", "gp", "pg"].contains flags then
          throw (IO.userError "unsupported substitution")
        if needle.toList.any (fun c => ".^$*[\\".toList.contains c) ||
            replacement.contains '\\' then
          throw (IO.userError "expected a literal substitution")
        pure (SedOp.replace needle (replacement.replace "&" needle)
          (flags.contains 'g') (flags.contains 'p'))
    | _ => throw (IO.userError "unsupported command")
  return ⟨first, last, op⟩

private def sedReplace (text needle replacement : String) (all : Bool) : String :=
  if all then text.replace needle replacement
  else match text.splitOn needle with
    | first :: second :: more => first ++ replacement ++ needle.intercalate (second :: more)
    | _ => text

private def sedCycle (commands : List SedCommand) (silent : Bool) (number : Nat)
    (text : String) : List String × Bool := Id.run do
  let mut line := text
  let mut output := #[]
  let mut quit := false
  for command in commands do
    if number < command.first || command.last.any (fun n => number > n) then continue
    match command.op with
    | .delete => return (output.toList, false)
    | .quit =>
        quit := true
        break
    | .print => output := output.push line
    | .replace needle replacement all printOnMatch =>
        -- Even an identity substitution such as s/x/&/p counts as a match.
        let shouldPrint := printOnMatch && line.contains needle
        line := sedReplace line needle replacement all
        if shouldPrint then output := output.push line
  if !silent then output := output.push line
  return (output.toList, quit)

def runSed : Applet := TextApplet.run "sed [-n] [-e SCRIPT] [FILE]..." fun args => do
  let opts ← TextApplet.parse args ["-n"] ["-e"]
  let (scripts, files) ← if opts.options.isEmpty then do
      let script :: files := opts.operands | throw (IO.userError "missing script")
      pure ([script], files)
    else pure (opts.options.reverse.map Prod.snd, opts.operands)
  let commands ← (scripts.flatMap (fun s => s.splitOn ";")).mapM parseSed
  let silent := opts.has "-n"
  let mut number := 0
  let mut pendingNl := false
  for file in operandsOrStdin files do
    let input ← if file == "-" then IO.getStdin else do
      let path : System.FilePath := file
      if (← path.metadata).type == .dir then throw (IO.userError "Is a directory")
      IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk path .read
    repeat
      let raw ← input.getLine
      if raw.isEmpty then break
      number := number + 1
      let terminated := raw.endsWith "\n"
      let line := if terminated then (raw.dropEnd 1).copy else raw
      let (output, quit) := sedCycle commands silent number line
      if !output.isEmpty then
        -- Separate output across files even when the preceding line lacked a newline.
        if pendingNl then putStr "\n"
        putStr (unlinesOf output terminated)
        pendingNl := !terminated
      if quit then return exitOk
  return exitOk

/-- Multicall registration for `sed`. -/
abbrev SedApplet := AppletTag "sed" runSed

end Lutils
