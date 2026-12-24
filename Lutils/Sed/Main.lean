/-
Usage: sed [-E] [-n] SCRIPT [FILE]... or sed [-E] [-n] -e SCRIPT [-e SCRIPT]... [FILE]...
Supports p, d, literal or extended s (optional g and p flags), and q with at most one numeric address.
-/
import Lutils.Shared.TextApplet

namespace Lutils

private opaque SedRegexImpl : NonemptyType.{0}
private def SedRegex := SedRegexImpl.type
private instance : Nonempty SedRegex := SedRegexImpl.property

@[extern "lu_sed_compile"] private opaque sedCompile (pattern : @& String)
    (lastGroup : UInt8) : IO SedRegex
@[extern "lu_sed_find"] private opaque sedFind (regex : @& SedRegex)
    (line : @& String) (start : USize) : IO (Array Nat)

private inductive SedPart where
  | literal (bytes : ByteArray)
  | group (index : Nat)

private def sedParts (replacement : String) : IO (Array SedPart × UInt8) := do
  let mut parts : Array SedPart := #[]
  let mut literal := ""
  let mut escaped := false
  let mut lastGroup := 0
  for c in replacement.toList do
    if !escaped && c == '\\' then
      escaped := true
      continue
    if (!escaped && c == '&') || (escaped && c.isDigit) then
      if !literal.isEmpty then
        parts := parts.push (.literal literal.toUTF8)
        literal := ""
      let index := if escaped then c.toNat - '0'.toNat else 0
      parts := parts.push (.group index)
      lastGroup := max lastGroup index
    else
      if escaped && c != '&' && c != '\\' then
        throw (IO.userError "unsupported replacement escape")
      literal := literal.push c
    escaped := false
  if escaped then throw (IO.userError "trailing backslash in replacement")
  if !literal.isEmpty then parts := parts.push (.literal literal.toUTF8)
  return (parts, lastGroup.toUInt8)

private inductive SedOp where
  | print
  | delete
  | quit
  | replace (needle replacement : String) (all printOnMatch : Bool)
  | extended (regex : SedRegex) (parts : Array SedPart) (all printOnMatch : Bool)

private structure SedCommand where
  first : Nat
  last : Option Nat
  op : SedOp

private def parseSed (extended : Bool) (script : String) : IO SedCommand := do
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
        let all := flags.contains 'g'
        let printOnMatch := flags.contains 'p'
        if extended then
          let (parts, lastGroup) ← sedParts replacement
          let regex ← sedCompile needle lastGroup
          pure (SedOp.extended regex parts all printOnMatch)
        else
          if needle.toList.any (fun c => ".^$*[\\".toList.contains c) ||
              replacement.contains '\\' then
            throw (IO.userError "expected a literal substitution")
          pure (SedOp.replace needle (replacement.replace "&" needle) all printOnMatch)
    | _ => throw (IO.userError "unsupported command")
  return ⟨first, last, op⟩

private def sedReplace (text needle replacement : String) (all : Bool) : String :=
  if all then text.replace needle replacement
  else match text.splitOn needle with
    | first :: second :: more => first ++ replacement ++ needle.intercalate (second :: more)
    | _ => text

private def sedReplaceExtended (line : String) (regex : SedRegex) (parts : Array SedPart)
    (all : Bool) : IO (Option String) := do
  let input := line.toUTF8
  let mut out := ByteArray.empty
  let mut search := 0
  let mut copied := 0
  let mut matched := false
  while search ≤ input.size do
    let bounds ← sedFind regex line search.toUSize
    if bounds.isEmpty then break
    let first := bounds[0]!
    let stop := bounds[1]!
    -- Skip an empty match immediately after a substitution, and always advance.
    if !matched || stop > copied then
      out := input.copySlice copied out out.size (first - copied) false
      for part in parts do
        match part with
        | .literal bytes => out := out ++ bytes
        | .group index =>
            let start := bounds[2 * index]!
            let len := bounds[2 * index + 1]! - start
            out := input.copySlice start out out.size len false
      copied := stop
      matched := true
      if !all then break
    search := if first == stop then stop + 1 else stop
  if !matched then return none
  out := input.copySlice copied out out.size (input.size - copied) false
  let some result := String.fromUTF8? out | throw (IO.userError "invalid UTF-8 after substitution")
  return some result

private def sedCycle (commands : List SedCommand) (silent : Bool) (number : Nat)
    (text : String) : IO (List String × Bool) := do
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
    | .extended regex parts all printOnMatch =>
        if let some result ← sedReplaceExtended line regex parts all then
          line := result
          if printOnMatch then output := output.push line
  if !silent then output := output.push line
  return (output.toList, quit)

def runSed : Applet := TextApplet.run "sed [-E] [-n] [-e SCRIPT] [FILE]..." fun args => do
  let opts ← TextApplet.parse args ["-n", "-E"] ["-e"]
  let (scripts, files) ← if opts.options.isEmpty then do
      let script :: files := opts.operands | throw (IO.userError "missing script")
      pure ([script], files)
    else pure (opts.options.reverse.map Prod.snd, opts.operands)
  let commands ← (scripts.flatMap (fun s => s.splitOn ";")).mapM (parseSed (opts.has "-E"))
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
      let (output, quit) ← sedCycle commands silent number line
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
