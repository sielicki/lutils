import Lutils.Shared.TextApplet

namespace Lutils

private opaque SedRegexImpl : NonemptyType.{0}
private def SedRegex := SedRegexImpl.type
private instance : Nonempty SedRegex := SedRegexImpl.property

@[extern "lu_sed_compile"] private opaque sedCompile (pattern : @& String)
    (lastGroup : UInt8) (extended : Bool) : IO SedRegex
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
      let value := if !escaped then c else match c with
        | 'n' => '\n'
        | 't' => '\t'
        | 'r' => '\r'
        | _ => c
      literal := literal.push value
    escaped := false
  if escaped then throw (IO.userError "trailing backslash in replacement")
  if !literal.isEmpty then parts := parts.push (.literal literal.toUTF8)
  return (parts, lastGroup.toUInt8)

private inductive SedOp where
  | print
  | delete
  | quit
  | substitute (regex : SedRegex) (parts : Array SedPart) (all printOnMatch : Bool)

private inductive SedAddress where
  | lines (first : Nat) (last : Option Nat)
  | pattern (regex : SedRegex)

private structure SedCommand where
  address : SedAddress
  negate : Bool
  op : SedOp

/-- Consume one delimited field. Command separators inside a field are data. -/
private def sedField (delim : Char) (chars : List Char) : IO (String × List Char) := do
  let mut field := ""
  let mut rest := chars
  repeat
    match rest with
    | [] => throw (IO.userError "unterminated expression")
    | '\\' :: c :: tail =>
        if c != delim then field := field.push '\\'
        field := field.push c
        rest := tail
    | c :: tail =>
        if c == delim then return (field, tail)
        field := field.push c
        rest := tail
  throw (IO.userError "unterminated expression")

private def sedAddress (extended : Bool) (chars : List Char) : IO (SedAddress × List Char) := do
  if let '/' :: body := chars then
    let (pattern, rest) ← sedField '/' body
    if pattern.isEmpty then throw (IO.userError "empty address")
    return (.pattern (← sedCompile pattern 0 extended), rest)
  let (address, rest) := chars.span (fun c => c.isDigit || c == ',')
  match (String.ofList address).splitOn "," with
  | [""] => return (.lines 1 none, rest)
  | [n] =>
      let i ← TextApplet.natural n
      return (.lines i (some i), rest)
  | [m, n] =>
      let i ← TextApplet.natural m
      let j ← TextApplet.natural n
      return (.lines i (some (max i j)), rest)
  | _ => throw (IO.userError "invalid address")

private def sedSeparator (c : Char) : Bool := c == ';' || c == '\n'

private def parseSed (extended : Bool) (script : String) : IO (List SedCommand) := do
  let mut rest := script.toList
  let mut commands : List SedCommand := []
  repeat
    rest := rest.dropWhile (fun c => isAsciiSpace c || sedSeparator c)
    if rest.isEmpty then break
    let (address, input) ← sedAddress extended rest
    rest := input.dropWhile isAsciiSpace
    let negate := rest.head? == some '!'
    if negate then rest := rest.tail.dropWhile isAsciiSpace
    let (op, remaining) ← match rest with
      | 'p' :: tail => pure (SedOp.print, tail)
      | 'd' :: tail => pure (SedOp.delete, tail)
      | 'q' :: tail => do
          if let .lines i (some j) := address then
            if i != j then throw (IO.userError "q accepts only one address")
          pure (SedOp.quit, tail)
      | 's' :: delim :: body => do
          let (needle, body) ← sedField delim body
          let (replacement, body) ← sedField delim body
          let (options, tail) := body.span (fun c => !sedSeparator c)
          let flags := (String.ofList options).trimAscii.copy
          if needle.isEmpty || !["", "g", "p", "gp", "pg"].contains flags then
            throw (IO.userError "unsupported substitution")
          let (parts, lastGroup) ← sedParts replacement
          let regex ← sedCompile needle lastGroup extended
          pure (SedOp.substitute regex parts (flags.contains 'g') (flags.contains 'p'), tail)
      | _ => throw (IO.userError "unsupported command")
    commands := ⟨address, negate, op⟩ :: commands
    rest := remaining.dropWhile (fun c => c == ' ' || c == '\t')
    if let c :: _ := rest then
      unless sedSeparator c do throw (IO.userError "unexpected characters after command")
  return commands.reverse

private def sedReplace (line : String) (regex : SedRegex) (parts : Array SedPart)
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
    let selected : Bool ← match command.address with
      | .lines first last => pure (number >= first && !last.any (fun n => number > n))
      | .pattern regex => do pure (!(← sedFind regex line 0).isEmpty)
    if selected == command.negate then continue
    match command.op with
    | .delete => return (output.toList, false)
    | .quit =>
        quit := true
        break
    | .print => output := output.push line
    | .substitute regex parts all printOnMatch =>
        if let some result ← sedReplace line regex parts all then
          line := result
          if printOnMatch then output := output.push line
  if !silent then output := output.push line
  return (output.toList, quit)

@[extern "lu_sed_replace_file"] private opaque sedReplaceFile (input : @& IO.FS.Handle)
    (name backup : @& String) (contents : @& ByteArray) : IO Unit

/-- In-place edits use a fresh cycle count per file. Read strictly so an invalid
UTF-8 file cannot be silently replaced with a lossy decoding. -/
private def sedEdit (commands : List SedCommand) (silent : Bool) (file suffix : String) :
    IO Bool := do
  let path : System.FilePath := file
  if (← path.metadata).type != .file then throw (IO.userError s!"{file}: expected a regular file")
  let handle ← IO.FS.Handle.mk path .read
  let some text := String.fromUTF8? (← (IO.FS.Stream.ofHandle handle).readBinToEnd)
    | throw (IO.userError s!"{file}: invalid UTF-8")
  let (lines, endsNl) := linesOf text
  let mut result := ""
  let mut quit := false
  let total := lines.length
  for line in lines, i in [:total] do
    let (output, stop) ← sedCycle commands silent (i + 1) line
    result := result ++ unlinesOf output (endsNl || i + 1 < total)
    if stop then
      quit := true
      break
  let backup := if suffix == "" || suffix == "*" then ""
    else if suffix.contains '*' then suffix.replace "*" file else file ++ suffix
  sedReplaceFile handle file backup result.toUTF8
  return quit

private structure SedArgs where
  silent : Bool := false
  extended : Bool := false
  inplace : Option String := none
  scripts : List String := []
  files : List String := []

private def sedArgs (args : List String) : IO SedArgs := do
  let mut opts : SedArgs := {}
  let mut rest := args
  while !rest.isEmpty do
    let arg := rest.headD ""
    rest := rest.tail
    if arg == "--" then
      opts := {opts with files := rest.reverse ++ opts.files}
      break
    else if arg == "--in-place" || arg.startsWith "--in-place=" then
      opts := {opts with inplace := some (arg.drop "--in-place=".length).copy}
    else if arg == "--regexp-extended" then opts := {opts with extended := true}
    else if arg == "--quiet" || arg == "--silent" then opts := {opts with silent := true}
    else if arg.startsWith "--expression=" then
      opts := {opts with scripts := (arg.drop "--expression=".length).copy :: opts.scripts}
    else if arg.startsWith "-" && arg != "-" then
      let mut flags := if arg == "--expression" then ['e'] else arg.toList.tail
      while !flags.isEmpty do
        let c := flags.headD '-'
        flags := flags.tail
        match c with
        | 'n' => opts := {opts with silent := true}
        | 'E' | 'r' => opts := {opts with extended := true}
        | 'i' =>
            opts := {opts with inplace := some (String.ofList flags)}
            break
        | 'e' =>
            if flags.isEmpty then
              let script :: more := rest | throw (IO.userError "missing script for -e")
              opts := {opts with scripts := script :: opts.scripts}
              rest := more
            else
              opts := {opts with scripts := String.ofList flags :: opts.scripts}
            break
        | _ => throw (IO.userError s!"unsupported option: {arg}")
    else opts := {opts with files := arg :: opts.files}
  let files := opts.files.reverse
  if opts.scripts.isEmpty then
    let script :: files := files | throw (IO.userError "missing script")
    return {opts with scripts := [script], files}
  return {opts with scripts := opts.scripts.reverse, files}

def runSed : Applet := TextApplet.run "sed [-En] [-i[SUFFIX]] [-e SCRIPT] [FILE]..." fun args => do
  let opts ← sedArgs args
  let commands := (← opts.scripts.mapM (parseSed opts.extended)).flatten
  let silent := opts.silent
  let files := opts.files
  if let some suffix := opts.inplace then
    if files.isEmpty then throw (IO.userError "no input files")
    for file in files do
      if ← sedEdit commands silent file suffix then break
    return exitOk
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
