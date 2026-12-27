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
  | beginGroup
  | endGroup
  | insert (text : String)
  | append (text : String)
  | change (text : String)
  | substitute (regex : Option SedRegex) (parts : Array SedPart) (all printOnMatch : Bool)

private inductive SedPoint where
  | number (n : Nat)
  | relative (n : Nat)
  | last
  | pattern (regex : SedRegex)

private inductive SedAddress where
  | all
  | single (point : SedPoint)
  | range (first last : SedPoint) (opened : IO.Ref (Option Nat))

private def SedPoint.test (point : SedPoint) (number first : Nat) (last : Bool)
    (line : String) (history : IO.Ref (Option SedRegex)) : IO Bool := do
  match point with
  | .number n => return if first == 0 then number == n else decide (number ≥ n)
  | .relative n => return decide (number ≥ first + n)
  | .last => return last
  | .pattern regex =>
      history.set (some regex)
      return !(← sedFind regex line 0).isEmpty

/-- Return whether to execute the operation and whether its range continues.
A regex end address starts matching on the record following the start. -/
private def SedAddress.select (address : SedAddress) (number : Nat) (last : Bool)
    (line : String) (history : IO.Ref (Option SedRegex)) : IO (Bool × Bool) := do
  match address with
  | .all => return (true, false)
  | .single point => return (← point.test number 0 last line history, false)
  | .range start stop opened =>
      let previous ← opened.get
      let zero := match start with
        | .number 0 => number == 1
        | _ => false
      if previous.isNone && !zero then
        unless ← start.test number 0 last line history do return (false, false)
      let first := previous.getD number
      let ending ← match stop with
        | .pattern _ => if previous.isNone && !zero then pure false else stop.test number first last line history
        | _ => stop.test number first last line history
      opened.set (if ending then none else some first)
      return (true, !ending)

private def SedAddress.needsLast : SedAddress → Bool
  | .single .last | .range .last _ _ | .range _ .last _ => true
  | _ => false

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

private def sedPoint (extended closing : Bool) (chars : List Char) : IO (SedPoint × List Char) := do
  if let '/' :: body := chars then
    let (pattern, rest) ← sedField '/' body
    if pattern.isEmpty then throw (IO.userError "empty address")
    return (.pattern (← sedCompile pattern 0 extended), rest)
  if let '$' :: rest := chars then return (.last, rest)
  let relative := closing && chars.head? == some '+'
  let (digits, rest) := (if relative then chars.tail else chars).span Char.isDigit
  let n ← TextApplet.natural (String.ofList digits)
  return (if relative then .relative n else .number n, rest)

private def sedAddress (extended : Bool) (chars : List Char) : IO (SedAddress × List Char) := do
  let c := chars.headD ' '
  if c != '/' && c != '$' && !c.isDigit then return (.all, chars)
  let (first, rest) ← sedPoint extended false chars
  if let ',' :: tail := rest.dropWhile isAsciiSpace then
    let (last, more) ← sedPoint extended true (tail.dropWhile isAsciiSpace)
    return (.range first last (← IO.mkRef none), more)
  return (.single first, rest)

/-- GNU a/i/c consume the rest of their line, including literal semicolons. -/
private def sedText (tail : List Char) : String × List Char := Id.run do
  let mut rest := tail.dropWhile (fun c => c == ' ' || c == '\t')
  if let '\\' :: more := rest then
    rest := if more.head? == some '\n' then more.tail else more
  let mut out := ""
  while !rest.isEmpty && rest.head? != some '\n' do
    if let '\\' :: c :: more := rest then
      out := out.push (if c == 'n' then '\n' else if c == 't' then '\t' else c)
      rest := more
    else
      out := out.push (rest.headD ' ')
      rest := rest.tail
  return (out, rest)

private def sedSeparator (c : Char) : Bool := c == ';' || c == '\n'

private def parseSed (extended : Bool) (script : String) : IO (List SedCommand) := do
  let mut rest := script.toList
  let mut commands : List SedCommand := []
  let mut depth := 0
  repeat
    rest := rest.dropWhile (fun c => isAsciiSpace c || sedSeparator c)
    if rest.isEmpty then break
    if let '}' :: tail := rest then
      if depth == 0 then throw (IO.userError "unexpected closing brace")
      commands := ⟨.all, false, .endGroup⟩ :: commands
      depth := depth - 1
      rest := tail
      continue
    let (address, input) ← sedAddress extended rest
    rest := input.dropWhile isAsciiSpace
    let negate := rest.head? == some '!'
    if negate then rest := rest.tail.dropWhile isAsciiSpace
    if let '{' :: tail := rest then
      commands := ⟨address, negate, .beginGroup⟩ :: commands
      depth := depth + 1
      rest := tail
      continue
    let (op, remaining) ← match rest with
      | 'p' :: tail => pure (SedOp.print, tail)
      | 'd' :: tail => pure (SedOp.delete, tail)
      | 'q' :: tail => do
          if let .range .. := address then throw (IO.userError "q accepts only one address")
          pure (SedOp.quit, tail)
      | 'i' :: tail => pure (Prod.map SedOp.insert id (sedText tail))
      | 'a' :: tail => pure (Prod.map SedOp.append id (sedText tail))
      | 'c' :: tail => pure (Prod.map SedOp.change id (sedText tail))
      | 's' :: delim :: body => do
          let (needle, body) ← sedField delim body
          let (replacement, body) ← sedField delim body
          let (options, tail) := body.span (fun c => !sedSeparator c && c != '}')
          let flags := (String.ofList options).trimAscii.copy
          if !["", "g", "p", "gp", "pg"].contains flags then
            throw (IO.userError "unsupported substitution")
          let (parts, lastGroup) ← sedParts replacement
          if needle.isEmpty && lastGroup != 0 then
            throw (IO.userError "capture references require an explicit pattern")
          let regex ← if needle.isEmpty then pure none else some <$> sedCompile needle lastGroup extended
          pure (SedOp.substitute regex parts (flags.contains 'g') (flags.contains 'p'), tail)
      | _ => throw (IO.userError "unsupported command")
    commands := ⟨address, negate, op⟩ :: commands
    rest := remaining.dropWhile (fun c => c == ' ' || c == '\t')
    if let c :: _ := rest then
      unless sedSeparator c || c == '}' do throw (IO.userError "unexpected characters after command")
  if depth != 0 then throw (IO.userError "unclosed command group")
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
    (last : Bool) (text : String) (history : IO.Ref (Option SedRegex)) : IO (List String × Bool × Bool) := do
  let mut line := text
  let mut output := #[]
  let mut pending : Array String := #[]
  let mut quit := false
  let mut forceNl := false
  let mut skipping := 0
  for command in commands do
    -- Skipped groups must not update inner ranges or the last regex.
    if skipping > 0 then
      match command.op with
      | .beginGroup => skipping := skipping + 1
      | .endGroup => skipping := skipping - 1
      | _ => pure ()
      continue
    let (selected, active) ← command.address.select number last line history
    if selected == command.negate then
      if let .beginGroup := command.op then skipping := 1
      continue
    match command.op with
    | .beginGroup | .endGroup => continue
    | .insert value =>
        output := output.push value
        forceNl := true
    | .append value => pending := pending.push value
    | .change value =>
        if !active then
          output := output.push value
          forceNl := true
        return ((output ++ pending).toList, false, forceNl || !pending.isEmpty)
    | .delete => return ((output ++ pending).toList, false, forceNl || !pending.isEmpty)
    | .quit =>
        quit := true
        break
    | .print =>
        output := output.push line
        forceNl := false
    | .substitute pattern parts all printOnMatch =>
        if pattern.isSome then history.set pattern
        let some regex ← history.get | throw (IO.userError "no previous regular expression")
        if let some result ← sedReplace line regex parts all then
          line := result
          if printOnMatch then
            output := output.push line
            forceNl := false
  if !silent then
    output := output.push line
    forceNl := false
  return ((output ++ pending).toList, quit, forceNl || !pending.isEmpty)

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
  for command in commands do
    if let .range _ _ opened := command.address then opened.set none
  let (lines, endsNl) := linesOf text
  let mut result := ""
  let mut quit := false
  let history ← IO.mkRef (none : Option SedRegex)
  let total := lines.length
  for line in lines, i in [:total] do
    let (output, stop, forceNl) ← sedCycle commands silent (i + 1) (i + 1 == total) line history
    result := result ++ unlinesOf output (forceNl || endsNl || i + 1 < total)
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
  let commands ← parseSed opts.extended ("\n".intercalate opts.scripts)
  let silent := opts.silent
  let files := opts.files
  if let some suffix := opts.inplace then
    if files.isEmpty then throw (IO.userError "no input files")
    for file in files do
      if ← sedEdit commands silent file suffix then break
    return exitOk
  let mut number := 0
  let mut pendingNl := false
  let history ← IO.mkRef (none : Option SedRegex)
  let lookAhead := commands.any (fun c => c.address.needsLast)
  let inputs := operandsOrStdin files
  for file in inputs, i in [:inputs.length] do
    let input ← if file == "-" then IO.getStdin else do
      let path : System.FilePath := file
      if (← path.metadata).type == .dir then throw (IO.userError "Is a directory")
      IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk path .read
    let mut buffered := ""
    repeat
      let raw ← if buffered.isEmpty then input.getLine else pure buffered
      if raw.isEmpty then break
      if lookAhead then buffered ← input.getLine
      number := number + 1
      let terminated := raw.endsWith "\n"
      let line := if terminated then (raw.dropEnd 1).copy else raw
      let last := lookAhead && buffered.isEmpty && i + 1 == inputs.length
      let (output, quit, forceNl) ← sedCycle commands silent number last line history
      let terminated := terminated || forceNl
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
