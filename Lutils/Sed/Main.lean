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
  | printFirst
  | printNumber
  | delete
  | quit (quiet : Bool)
  | branch (onSuccess : Option Bool)
  | store (append : Bool)
  | load (append : Bool)
  | exchange
  | clear
  | translate (table : Std.HashMap Char Char)
  | beginGroup
  | endGroup
  | insert (text : String)
  | append (text : String)
  | change (text : String)
  | substitute (regex : Option SedRegex) (sections : Array SedSection) (flags : SedFlags)

private inductive SedPoint where
  | number (n : Nat)
  | relative (n : Nat)
  | step (start stride : Nat)
  | multiple (stride : Nat)
  | last
  | pattern (regex : SedRegex)

private inductive SedAddress where
  | all
  | single (point : SedPoint)
  | range (start stop : SedPoint)

/-- Each range belongs to its command. A stream shares this state across
operands, while each in-place edit starts with a fresh state. -/
private structure SedState where
  hold : String := ""
  holdTerminated : Bool := true
  opened : Std.HashMap Nat Nat := {}
  history : Option SedRegex := none
  consultedLast : Bool := false

private abbrev SedEval := StateT SedState (Except String)

namespace Sed

def stepMatches (start stride number : Nat) : Bool :=
  decide (start ≤ number ∧ (number - start) % stride = 0)

/-- A stepped address selects exactly its arithmetic progression. -/
theorem stepMatches_iff (start stride number : Nat) :
    stepMatches start stride number = true ↔ ∃ k, number = start + stride * k := by
  rw [stepMatches, decide_eq_true_eq, ← Nat.dvd_iff_mod_eq_zero]
  constructor
  · rintro ⟨le, k, eq⟩
    exact ⟨k, by omega⟩
  · rintro ⟨k, rfl⟩
    exact ⟨Nat.le_add_right _ _, k, by omega⟩

end Sed

private def SedPoint.test (point : SedPoint) (number first : Nat) (last : Bool)
    (line : String) : SedEval Bool := do
  match point with
  | .number n => return if first == 0 then number == n else decide (number ≥ n)
  | .relative n => return decide (number ≥ first + n)
  | .step start stride => return Sed.stepMatches start stride number
  | .multiple stride => return first < number && number % stride == 0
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
  if closing && chars.head? == some '~' then
    let (digits, rest) := chars.tail.span Char.isDigit
    let stride ← TextApplet.parseNatural (String.ofList digits)
    if stride == 0 then throw "expected a positive range step"
    return (.multiple stride, rest)
  let relative := closing && chars.head? == some '+'
  let (digits, rest) := (if relative then chars.tail else chars).span Char.isDigit
  let n ← TextApplet.parseNatural (String.ofList digits)
  if !relative && rest.head? == some '~' then
    let (step, tail) := rest.tail.span Char.isDigit
    let stride ← TextApplet.parseNatural (String.ofList step)
    if stride == 0 && n == 0 then throw "invalid line address"
    return (if stride == 0 then .number n else .step n stride, tail)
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

private def sedAlphabet (delim : Char) (chars : List Char) :
    Except String (List Char × List Char) :=
  go [] chars
where
  go (rev : List Char) : List Char → Except String (List Char × List Char)
    | [] => .error "unterminated transliteration"
    | c :: tail =>
      if c == delim then .ok (rev.reverse, tail)
      else if c != '\\' then go (c :: rev) tail
      else match tail with
        | [] => .error "trailing backslash in transliteration"
        | escape :: more =>
          if escape == delim then go (escape :: rev) more
          else
            match escape with
            | 'n' => go ('\n' :: rev) more
            | 't' => go ('\t' :: rev) more
            | 'r' => go ('\r' :: rev) more
            | 'a' => go ('\x07' :: rev) more
            | 'f' => go ('\x0c' :: rev) more
            | 'v' => go ('\x0b' :: rev) more
            | 'x' | 'o' | 'd' | 'c' => .error "unsupported transliteration escape"
            | _ => go (escape :: rev) more

private def sedTranslate (delim : Char) (chars : List Char) : Except String (SedOp × List Char) := do
  let (source, rest) ← sedAlphabet delim chars
  let (target, tail) ← sedAlphabet delim rest
  if source.length != target.length then throw "transliteration strings have different lengths"
  let mut table : Std.HashMap Char Char := {}
  for a in source, b in target do table := table.insert a b
  return (.translate table, tail)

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
      | 'P' :: tail => pure (SedOp.printFirst, tail)
      | '=' :: tail => pure (SedOp.printNumber, tail)
      | 'd' :: tail => pure (SedOp.delete, tail)
      | 'q' :: tail | 'Q' :: tail => do
          if let .range .. := address then throw "quit accepts only one address"
          pure (SedOp.quit (rest.head? == some 'Q'), tail)
      | 'b' :: tail => pure (SedOp.branch none, tail)
      | 't' :: tail => pure (SedOp.branch (some true), tail)
      | 'T' :: tail => pure (SedOp.branch (some false), tail)
      | 'h' :: tail => pure (SedOp.store false, tail)
      | 'H' :: tail => pure (SedOp.store true, tail)
      | 'g' :: tail => pure (SedOp.load false, tail)
      | 'G' :: tail => pure (SedOp.load true, tail)
      | 'x' :: tail => pure (SedOp.exchange, tail)
      | 'z' :: tail => pure (SedOp.clear, tail)
      | 'y' :: delim :: body => sedTranslate delim body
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
def finishCycle (output pending : Array String) (quit outputTerminated : Bool)
    (autoPrint : Option String) (lineTerminated : Bool := false) : List String × Bool × Bool :=
  let (output, terminated) := match autoPrint with
    | some line => (output.push line, lineTerminated)
    | none => (output, outputTerminated)
  ((output ++ pending).toList, quit, terminated || !pending.isEmpty)

/-- Each deferred append goes last and forces a newline, even on early exit. -/
theorem finishCycle_push (output pending : Array String) (quit outputTerminated lineTerminated : Bool)
    (autoPrint : Option String) (text : String) :
    finishCycle output (pending.push text) quit outputTerminated autoPrint lineTerminated =
      ((finishCycle output pending quit outputTerminated autoPrint lineTerminated).1 ++ [text],
        quit, true) := by
  cases autoPrint <;> simp [finishCycle]

#guard finishCycle #["before"] #["one", "two"] true false (some "line") ==
  (["before", "line", "one", "two"], true, true)
#guard finishCycle #[] #["after"] false false none == (["after"], false, true)
#guard finishCycle #["before"] #[] false true (some "line") == (["before", "line"], false, false)
#guard finishCycle #["change"] #[] false true none == (["change"], false, true)

end Sed

private def sedCycle (commands : Array SedCommand) (silent : Bool) (number : Nat)
    (last : Bool) (text : String) (zero terminated : Bool) : SedEval (List String × Bool × Bool) := do
  let separator := if zero then '\x00' else '\n'
  let mut line := text
  let mut lineTerminated := terminated
  let mut substituted := false
  let mut output := #[]
  let mut pending : Array String := #[]
  let mut quit := false
  let mut outputTerminated := false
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
        outputTerminated := true
    | .append value => pending := pending.push value
    | .change value =>
        if !active then
          output := output.push value
          outputTerminated := true
        return Sed.finishCycle output pending false outputTerminated none
    | .delete => return Sed.finishCycle output pending false outputTerminated none
    | .quit quiet =>
        if quiet then return Sed.finishCycle output #[] true outputTerminated none
        quit := true
        break
    | .branch onSuccess =>
        -- Without a label, branch to normal end-of-cycle printing.
        if onSuccess.isNone || onSuccess == some substituted then break
        substituted := false
    | .store append =>
        let s ← get
        let hold := if append then s.hold.push separator ++ line else line
        set { s with hold, holdTerminated := lineTerminated }
    | .load append =>
        let s ← get
        line := if append then line.push separator ++ s.hold else s.hold
        lineTerminated := s.holdTerminated
    | .exchange =>
        let s ← get
        set { s with hold := line, holdTerminated := lineTerminated }
        line := s.hold
        lineTerminated := s.holdTerminated
    | .clear => line := ""
    | .translate table =>
        line := String.ofList (line.toList.map fun c => table[c]?.getD c)
    | .printNumber =>
        output := output.push (toString number)
        outputTerminated := true
    | .printFirst =>
        let first := (line.takeWhile (· != separator)).copy
        output := output.push first
        outputTerminated := first != line || lineTerminated
    | .print =>
        output := output.push line
        outputTerminated := lineTerminated
    | .substitute pattern sections flags =>
        if pattern.isSome then modify fun state => { state with history := pattern }
        let some regex := (← get).history | throw "no previous regular expression"
        let occurrence := flags.occurrence.getD 1
        if let some result ← sedReplaceSections line regex sections flags.all occurrence then
          line := result
          substituted := true
          if flags.printOnMatch then
            output := output.push line
            outputTerminated := lineTerminated
  let autoPrint := if silent then none else some line
  return Sed.finishCycle output pending quit outputTerminated autoPrint lineTerminated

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
    let terminated := endsNl || i + 1 < total
    let ((output, stop, outputTerminated), next) ←
      (sedCycle commands silent (i + 1) (i + 1 == total) line zero terminated).run state
    state := next
    result := result ++ sedOutput zero output outputTerminated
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
#guard match parseSed false "1~2p;$=" with
  | .ok cmds => (sedEditText cmds true "a\nb\nc").toOption == some ("a\nc\n3\n", false)
  | .error _ => false
#guard match parseSed false "1h;2G;3Q" with
  | .ok cmds => (sedEditText cmds false "one\ntwo\nthree\n").toOption ==
      some ("one\ntwo\none\n", true)
  | .error _ => false
#guard match parseSed false "1h;2G" with
  | .ok cmds => (sedEditText cmds false "one\nrow\x00two" true).toOption ==
      some ("one\nrow\x00two\x00one\nrow\x00", false)
  | .error _ => false
#guard match parseSed false "s/a/A/;t;y/bc/cb/" with
  | .ok cmds => (sedEditText cmds false "ab\nbc").toOption == some ("Ab\ncb", false)
  | .error _ => false
#guard (parseSed false "y/abc/xy/").toOption.isNone
#guard (parseSed false "2,3Q").toOption.isNone
#guard (parseSed false "b missing").toOption.isNone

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
    return FileStat.typeBits info.mode == FileStat.regularType &&
      info.size == Int.ofNat script.utf8ByteSize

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
  let ((output, quit, terminated), state) ←
    (sedCycle commands silent number isLast input.text zero input.terminated).run step.state
  if output.isEmpty then return ({ step with number, state }, "", quit)
  let sep := if step.needsSeparator then (if zero then "\x00" else "\n") else ""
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
