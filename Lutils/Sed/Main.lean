-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.DelimitedReader
import Lutils.Shared.Filesystem
import Lutils.Shared.PipeReader
import Lutils.Shared.TextApplet
import Lutils.Shared.Substitution
import Std.Data.HashMap

namespace Lutils

private structure SedFlags where
  all : Bool := false
  printOnMatch : Bool := false
  insensitive : Bool := false
  occurrence : Option Nat := none

private def sedFlags (input : List Char) : Except String SedFlags := do
  let mut flags : SedFlags := {}
  let mut rest := input
  while !rest.isEmpty do
    let c :: tail := rest | break
    rest := tail
    if isAsciiSpace c then continue
    match c with
    | 'I' | 'i' => flags := { flags with insensitive := true }
    | 'g' =>
      if flags.all then throw "multiple g options"
      flags := { flags with all := true }
    | 'p' =>
      if flags.printOnMatch then throw "multiple p options"
      flags := { flags with printOnMatch := true }
    | _ =>
      unless c.isDigit do throw "unsupported substitution"
      if flags.occurrence.isSome then throw "multiple number options"
      let (digits, more) := tail.span Char.isDigit
      let n ← TextApplet.parseNatural (String.ofList (c :: digits))
      if n == 0 then throw "number option may not be zero"
      flags := { flags with occurrence := some n }
      rest := more
  return flags

private inductive SedOp where
  | print
  | delete
  | quit
  | beginGroup
  | endGroup
  | insert (text : String)
  | append (text : String)
  | change (text : String)
  | substitute (regex : Option SedRegex) (sections : Array SedSection) (flags : SedFlags)

private inductive SedPoint where
  | number (n : Nat)
  | relative (n : Nat)
  | last
  | pattern (regex : SedRegex)

private inductive SedAddress where
  | all
  | single (point : SedPoint)
  | range (start stop : SedPoint)

/-- Each range belongs to its command. A stream shares this state across
operands, while each in-place edit starts with a fresh state. -/
private structure SedState where
  opened : Std.HashMap Nat Nat := {}
  history : Option SedRegex := none
  consultedLast : Bool := false

private abbrev SedEval := StateT SedState (Except String)

private def SedPoint.test (point : SedPoint) (number first : Nat) (last : Bool)
    (line : String) : SedEval Bool := do
  match point with
  | .number n => return if first == 0 then number == n else decide (number ≥ n)
  | .relative n => return decide (number ≥ first + n)
  | .last =>
      modify fun s => { s with consultedLast := true }
      return last
  | .pattern regex =>
      modify fun state => { state with history := some regex }
      return !(← sedFind regex line.toUTF8 0).isEmpty

/-- Return whether to execute the operation and whether its range continues.
A regex end address starts matching on the record following the start. -/
private def SedAddress.select (address : SedAddress) (index number : Nat) (last : Bool)
    (line : String) : SedEval (Bool × Bool) := do
  match address with
  | .all => return (true, false)
  | .single point => return (← point.test number 0 last line, false)
  | .range start stop =>
      let previous := (← get).opened[index]?
      let zero := match start with
        | .number 0 => number == 1
        | _ => false
      if previous.isNone && !zero then
        unless ← start.test number 0 last line do return (false, false)
      let first := previous.getD number
      let ending ← match stop with
        | .pattern _ => if previous.isNone && !zero then pure false else stop.test number first last line
        | _ => stop.test number first last line
      modify fun state => { state with opened :=
        if ending then state.opened.erase index else state.opened.insert index first }
      return (true, !ending)

private def SedAddress.needsLast : SedAddress → Bool
  | .single .last | .range .last _ | .range _ .last => true
  | _ => false

private structure SedCommand where
  address : SedAddress
  negate : Bool
  op : SedOp

private def sedPoint (extended closing : Bool) (chars : List Char) :
    Except String (SedPoint × List Char) := do
  if let '/' :: body := chars then
    let (pattern, rest) ← sedField '/' body
    if pattern.isEmpty then throw "empty address"
    return (.pattern (← sedCompile pattern 0 extended), rest)
  if let '$' :: rest := chars then return (.last, rest)
  let relative := closing && chars.head? == some '+'
  let (digits, rest) := (if relative then chars.tail else chars).span Char.isDigit
  let n ← TextApplet.parseNatural (String.ofList digits)
  return (if relative then .relative n else .number n, rest)

private def sedAddress (extended : Bool) (chars : List Char) :
    Except String (SedAddress × List Char) := do
  let c := chars.headD ' '
  if c != '/' && c != '$' && !c.isDigit then return (.all, chars)
  let (start, rest) ← sedPoint extended false chars
  if let ',' :: tail := rest.dropWhile isAsciiSpace then
    let (stop, more) ← sedPoint extended true (tail.dropWhile isAsciiSpace)
    return (.range start stop, more)
  return (.single start, rest)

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

private def parseSed (extended : Bool) (script : String) : Except String (Array SedCommand) := do
  let mut rest := script.toList
  let mut commands : Array SedCommand := #[]
  let mut depth := 0
  repeat
    rest := rest.dropWhile (fun c => isAsciiSpace c || sedSeparator c)
    if rest.isEmpty then break
    if rest.head? == some '#' then
      rest := rest.dropWhile (· != '\n')
      continue
    if let '}' :: tail := rest then
      if depth == 0 then throw "unexpected closing brace"
      commands := commands.push ⟨.all, false, .endGroup⟩
      depth := depth - 1
      rest := tail
      continue
    let (address, input) ← sedAddress extended rest
    rest := input.dropWhile isAsciiSpace
    let negate := rest.head? == some '!'
    if negate then rest := rest.tail.dropWhile isAsciiSpace
    if let '{' :: tail := rest then
      commands := commands.push ⟨address, negate, .beginGroup⟩
      depth := depth + 1
      rest := tail
      continue
    let (op, remaining) ← match rest with
      | 'p' :: tail => pure (SedOp.print, tail)
      | 'd' :: tail => pure (SedOp.delete, tail)
      | 'q' :: tail => do
          if let .range .. := address then throw "q accepts only one address"
          pure (SedOp.quit, tail)
      | 'i' :: tail => pure (Prod.map SedOp.insert id (sedText tail))
      | 'a' :: tail => pure (Prod.map SedOp.append id (sedText tail))
      | 'c' :: tail => pure (Prod.map SedOp.change id (sedText tail))
      | 's' :: delim :: body => do
          let (needle, body) ← sedField delim body
          let (replacement, body) ← sedField delim body
          let (options, tail) := body.span (fun c => !sedSeparator c && c != '}')
          let flags ← sedFlags options
          let (sections, lastGroup) ← sedSections replacement
          if needle.isEmpty && lastGroup != 0 then
            throw "capture references require an explicit pattern"
          if needle.isEmpty && flags.insensitive then throw "modifiers require an explicit pattern"
          let regex ← if needle.isEmpty then pure none
            else some <$> sedCompile needle lastGroup extended flags.insensitive
          pure (SedOp.substitute regex sections flags, tail)
      | _ => throw "unsupported command"
    commands := commands.push ⟨address, negate, op⟩
    rest := remaining.dropWhile (fun c => c == ' ' || c == '\t')
    if let c :: _ := rest then
      unless sedSeparator c || c == '}' do throw "unexpected characters after command"
  if depth != 0 then throw "unclosed command group"
  return commands

namespace Sed

/-- Print the pattern space when requested, then flush text queued by `a`. -/
def finishCycle (output pending : Array String) (quit forceNl : Bool)
    (autoPrint : Option String) : List String × Bool × Bool :=
  let (output, forceNl) := match autoPrint with
    | some line => (output.push line, false)
    | none => (output, forceNl)
  ((output ++ pending).toList, quit, forceNl || !pending.isEmpty)

/-- Each deferred append goes last and forces a newline, even on early exit. -/
theorem finishCycle_push (output pending : Array String) (quit forceNl : Bool)
    (autoPrint : Option String) (text : String) :
    finishCycle output (pending.push text) quit forceNl autoPrint =
      ((finishCycle output pending quit forceNl autoPrint).1 ++ [text], quit, true) := by
  cases autoPrint <;> simp [finishCycle]

#guard finishCycle #["before"] #["one", "two"] true false (some "line") ==
  (["before", "line", "one", "two"], true, true)
#guard finishCycle #[] #["after"] false false none == (["after"], false, true)
#guard finishCycle #["before"] #[] false true (some "line") == (["before", "line"], false, false)
#guard finishCycle #["change"] #[] false true none == (["change"], false, true)

end Sed

private def sedCycle (commands : Array SedCommand) (silent : Bool) (number : Nat)
    (last : Bool) (text : String) : SedEval (List String × Bool × Bool) := do
  let mut line := text
  let mut output := #[]
  let mut pending : Array String := #[]
  let mut quit := false
  let mut forceNl := false
  let mut skipping := 0
  for h : index in [:commands.size] do
    let command := commands[index]
    -- Skipped groups must not update inner ranges or the last regex.
    if skipping > 0 then
      match command.op with
      | .beginGroup => skipping := skipping + 1
      | .endGroup => skipping := skipping - 1
      | _ => pure ()
      continue
    let (selected, active) ← command.address.select index number last line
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
        return Sed.finishCycle output pending false forceNl none
    | .delete => return Sed.finishCycle output pending false forceNl none
    | .quit =>
        quit := true
        break
    | .print =>
        output := output.push line
        forceNl := false
    | .substitute pattern sections flags =>
        if pattern.isSome then modify fun state => { state with history := pattern }
        let some regex := (← get).history | throw "no previous regular expression"
        let occurrence := flags.occurrence.getD 1
        if let some result ← sedReplaceSections line regex sections flags.all occurrence then
          line := result
          if flags.printOnMatch then
            output := output.push line
            forceNl := false
  return Sed.finishCycle output pending quit forceNl (if silent then none else some line)

/-- Newlines within a NUL-delimited pattern space are ordinary data. -/
private def sedRecords (zero : Bool) (text : String) : List String × Bool :=
  if !zero then linesOf text
  else if text.isEmpty then ([], false)
  else
    let parts := text.splitToList (· == '\x00')
    if text.endsWith "\x00" then (parts.dropLast, true) else (parts, false)

private def sedOutput (zero : Bool) (lines : List String) (terminated : Bool) : String :=
  match lines with
  | [] => ""
  | first :: more =>
    let sep := if zero then "\x00" else "\n"
    let body := more.foldl (fun acc item => acc ++ sep ++ item) first
    if terminated then body ++ sep else body

private theorem sedOutput_singleton (zero terminated : Bool) (s : String) :
    sedOutput zero [s] terminated =
      if terminated then s ++ (if zero then "\x00" else "\n") else s := rfl

private def sedEditText (commands : Array SedCommand) (silent : Bool) (text : String)
    (zero : Bool := false) : Except String (String × Bool) := do
  let (lines, endsNl) := sedRecords zero text
  let mut result := ""
  let mut quit := false
  let mut state : SedState := {}
  let total := lines.length
  for line in lines, i in [:total] do
    let ((output, stop, forceNl), next) ←
      (sedCycle commands silent (i + 1) (i + 1 == total) line).run state
    state := next
    result := result ++ sedOutput zero output (forceNl || endsNl || i + 1 < total)
    if stop then
      quit := true
      break
  return (result, quit)

#guard match parseSed false "/keep/!{ /other/d; s/a/b/ };s//saved/" with
  | .ok cmds => (sedEditText cmds false "keep\nother\na\n").toOption == some ("saved\nb\n", false)
  | .error _ => false
#guard match parseSed false "1,2p;2,3p" with
  | .ok cmds => (sedEditText cmds true "a\nb\nc").toOption == some ("a\nb\nb\nc", false)
  | .error _ => false
#guard (parseSed false "1,2q").toOption.isNone
#guard (parseSed true "s//\\1/").toOption.isNone
#guard match parseSed true "s/(b?)-/\\u\\1x/g" with
  | .ok cmds => (sedEditText cmds false "a-b-").toOption == some ("aXBx", false)
  | .error _ => false
#guard match parseSed true "s/(b?)-/x\\u\\1/g" with
  | .ok cmds => (sedEditText cmds false "a-b-").toOption == some ("axxB", false)
  | .error _ => false
#guard match parseSed false "s/abc/\\L\\u&\\E!/2Ig" with
  | .ok cmds => (sedEditText cmds false "AbC abc ABC").toOption == some ("AbC Abc! Abc!", false)
  | .error _ => false
#guard (parseSed false "s/a/x/0").toOption.isNone
#guard (parseSed false "s/a/x/2g3").toOption.isNone
#guard (parseSed false "s//x/I").toOption.isNone

/-- In-place edits use a fresh cycle count per file. Read strictly so an invalid
UTF-8 file cannot be silently replaced with a lossy decoding. -/
private def sedEdit (commands : Array SedCommand) (silent zero : Bool) (file suffix : String) :
    IO Bool := do
  let path : System.FilePath := file
  if (← path.metadata).type != .file then throw (IO.userError s!"{file}: expected a regular file")
  let handle ← IO.FS.Handle.mk path .read
  let some text := String.fromUTF8? (← (IO.FS.Stream.ofHandle handle).readBinToEnd)
    | throw (IO.userError s!"{file}: invalid UTF-8")
  let (result, quit) ← IO.ofExcept (sedEditText commands silent text zero)
  let backup := if suffix == "" || suffix == "*" then ""
    else if suffix.contains '*' then suffix.replace "*" file else file ++ suffix
  Filesystem.replaceFile handle file backup result.toUTF8
  return quit

private inductive SedScript where
  | expression (text : String)
  | file (path : String)
  deriving BEq

private def SedScript.load : SedScript → IO String
  | .expression text => pure text
  | .file path => do
    let some text := String.fromUTF8? (← readOperandBytes path)
      | throw (IO.userError s!"{path}: invalid UTF-8 script")
    return text

/-- GNU sed recognizes a leading #n only at byte zero of the first script.
For file sources this requires a seekable stream. Regular files redirected
to stdin may already have been partially consumed before the command. -/
private def sedMagicQuiet (sources : List SedScript) (scripts : List String) : IO Bool := do
  let source :: _ := sources | return false
  let script :: _ := scripts | return false
  unless script.startsWith "#n" do return false
  match source with
  | .expression _ => return true
  | .file file =>
    let info ← if file == "-" then FileStat.Snapshot.info <$> FileStat.fstat 0
      else FileStat.read file true
    return FileStat.typeBits info.mode == 0o100000 && info.size == Int.ofNat script.utf8ByteSize

private structure SedArgs where
  separate : Bool := false
  zero : Bool := false
  unbuffered : Bool := false
  silent : Bool := false
  extended : Bool := false
  inplace : Option String := none
  scripts : List SedScript := []
  files : List String := []

private def sedArgs (args : List String) : Except String SedArgs := do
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
    else if arg == "--separate" then opts := {opts with separate := true}
    else if arg == "--null-data" then opts := {opts with zero := true}
    else if arg == "--unbuffered" then opts := {opts with unbuffered := true}
    else if arg.startsWith "--expression=" then
      opts := {opts with scripts := .expression (arg.drop "--expression=".length).copy :: opts.scripts}
    else if arg.startsWith "--file=" then
      opts := {opts with scripts := .file (arg.drop "--file=".length).copy :: opts.scripts}
    else if arg.startsWith "-" && arg != "-" then
      let mut flags := match arg with
        | "--expression" => ['e']
        | "--file" => ['f']
        | _ => arg.toList.tail
      while !flags.isEmpty do
        let c := flags.headD '-'
        flags := flags.tail
        match c with
        | 'n' => opts := {opts with silent := true}
        | 's' => opts := {opts with separate := true}
        | 'z' => opts := {opts with zero := true}
        | 'u' => opts := {opts with unbuffered := true}
        | 'E' | 'r' => opts := {opts with extended := true}
        | 'i' =>
            opts := {opts with inplace := some (String.ofList flags)}
            break
        | 'e' | 'f' =>
            let wrap := if c == 'f' then SedScript.file else SedScript.expression
            let (value, more) ←
              if flags.isEmpty then
                let value :: more := rest | throw s!"missing argument for -{c}"
                pure (value, more)
              else pure (String.ofList flags, rest)
            opts := {opts with scripts := wrap value :: opts.scripts}
            rest := more
            break
        | _ => throw s!"unsupported option: {arg}"
    else opts := {opts with files := arg :: opts.files}
  let files := opts.files.reverse
  if opts.scripts.isEmpty then
    let script :: files := files | throw "missing script"
    return {opts with scripts := [.expression script], files}
  return {opts with scripts := opts.scripts.reverse, files}

#guard match sedArgs ["-Ene", "1p", "--expression=2q", "--", "-f"] with
  | .ok opts => opts.extended && opts.silent && opts.scripts == [.expression "1p", .expression "2q"] && opts.files == ["-f"]
  | .error _ => false
#guard (sedArgs ["-e"]).toOption.isNone

#guard (sedArgs ["--file"]).toOption.isNone
#guard (sedArgs ["-znfprog", "--expression=2p", "--file", "more", "--", "-"]).toOption.any
  fun opts => opts.silent && opts.zero && opts.files == ["-"] &&
    opts.scripts == [.file "prog", .expression "2p", .file "more"]
#guard match parseSed false "# before\ns/^/x/" with
  | .ok cmds => (sedEditText cmds false "a\nb\x00\x00c" true).toOption ==
      some ("xa\nb\x00x\x00xc", false)
  | .error _ => false

private def sedReader (opts : SedArgs) (file : String) : IO DelimitedReader := do
  let terminator : UInt8 := if opts.zero then 0 else 10
  if file == "-" then
    let stdin ← IO.getStdin
    let read := if opts.unbuffered then readPipeByte else readPipeChunk
    return { handle := { stdin with read := fun _ => read }, terminator }
  let path : System.FilePath := file
  let md ← path.metadata
  if md.type == .dir then throw (IO.userError "Is a directory")
  let handle ← IO.FS.Handle.mk path .read
  return { handle := IO.FS.Stream.ofHandle handle, terminator,
           chunkSize := if !opts.unbuffered && md.type == .file then 65536 else 1 }

private structure SedInput where
  text : String
  terminated : Bool

private structure SedProgress where
  number : Nat := 0
  state : SedState := {}
  needsSeparator : Bool := false

/-- Print a separator between output records even when a previous operand
lacked a terminator. Suppressed output does not consume that separator. -/
private def sedAdvance (commands : Array SedCommand) (silent zero : Bool)
    (step : SedProgress) (input : SedInput) (isLast : Bool) :
    Except String (SedProgress × String × Bool) := do
  let number := step.number + 1
  let ((output, quit, forceNl), state) ←
    (sedCycle commands silent number isLast input.text).run step.state
  if output.isEmpty then return ({ step with number, state }, "", quit)
  let sep := if step.needsSeparator then (if zero then "\x00" else "\n") else ""
  let terminated := input.terminated || forceNl
  return (⟨number, state, !terminated⟩, sep ++ sedOutput zero output terminated, quit)

/-- At a record boundary a single byte is enough to disprove `$`. Preserve it
for the next cycle without blocking on the rest of the line. -/
private def sedPeek (reader : DelimitedReader) : IO DelimitedReader := do
  if reader.ended || reader.cursor < reader.buffer.size then return reader
  let buffer ← reader.handle.read reader.chunkSize
  return { reader with buffer, cursor := 0, ended := buffer.isEmpty }

private abbrev SedResult := Except String (SedProgress × String × Bool)

/-- Only defer a cycle that reached a last-record address. Keep its nonfinal
result so that only the actual last line ever needs a second evaluation.
In particular, `1q;$p` must not read another record before quitting. -/
private def sedStream (opts : SedArgs) (commands : Array SedCommand) (silent : Bool) :
    IO Unit := do
  let advance := sedAdvance commands silent opts.zero
  let emit (result : SedResult) : IO (SedProgress × Bool) := do
    let (next, output, quit) ← IO.ofExcept result
    unless output.isEmpty do writeStdout output.toUTF8
    pure ({ next with state.consultedLast := false }, quit)
  let lookAhead := commands.any (fun c => c.address.needsLast)
  let mut step : SedProgress := {}
  let mut waiting : Option (SedInput × SedResult) := none
  for file in operandsOrStdin opts.files do
    let mut reader ← sedReader opts file
    repeat
      if let some (_, result) := waiting then
        reader ← sedPeek reader
        if reader.ended then break
        let (after, quit) ← emit result
        if quit then return
        step := after
        waiting := none
      let (next, some record) ← reader.next | break
      reader := next
      let some text := String.fromUTF8? record.bytes | throw (IO.userError s!"{file}: invalid UTF-8")
      let current : SedInput := ⟨text, !reader.ended⟩
      let result := advance step current false
      -- A failed speculative cycle may have taken a nonfinal-only branch.
      if lookAhead && !(result.toOption.any fun r => !r.1.state.consultedLast) then
        waiting := some (current, result)
      else
        let (after, quit) ← emit result
        if quit then return
        step := after
    if opts.separate then
      if let some (line, _) := waiting then
        let (after, quit) ← emit (advance step line true)
        if quit then return
        step := after
      waiting := none
      step := { needsSeparator := step.needsSeparator }
  if let some (line, _) := waiting then
    discard <| emit (advance step line true)

def runSed : Applet := TextApplet.run
    "sed [-Ensuz] [-i[SUFFIX]] [-e SCRIPT] [-f FILE] [FILE]..." fun args => do
  let opts ← IO.ofExcept (sedArgs args)
  let scripts ← opts.scripts.mapM SedScript.load
  let script := "\n".intercalate scripts
  let commands ← IO.ofExcept (parseSed opts.extended script)
  let silent := opts.silent || (← sedMagicQuiet opts.scripts scripts)
  if let some suffix := opts.inplace then
    if opts.files.isEmpty then throw (IO.userError "no input files")
    for file in opts.files do
      if ← sedEdit commands silent opts.zero file suffix then break
  else sedStream opts commands silent
  return exitOk

/-- Standalone entry point for `sed`. -/
abbrev SedApplet := AppletTag "sed" runSed

end Lutils
