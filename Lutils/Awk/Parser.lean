-- SPDX-License-Identifier: Apache-2.0
/- Parse all actions before reading any records or executing BEGIN. -/
import Lutils.Awk.Program
import Lutils.Shared.Cli

namespace Lutils.Awk

inductive Source where
  | script (text : String)
  | file (path : String)
  deriving BEq

private def identifier (name : String) : Bool :=
  match name.toList with
  | [] => false
  | c :: tail => (c == '_' || (c.isAlphanum && !c.isDigit)) &&
      tail.all (fun ch => ch.isAlphanum || ch == '_')

-- These have special semantics and cannot be ordinary scalar bindings.
private def scalar (name : String) : Bool :=
  identifier name && !["BEGIN", "END", "print", "printf", "gsub", "length", "toupper",
    "NF", "NR", "FNR", "FILENAME", "FS", "OFS", "RS", "ORS", "OFMT", "CONVFMT", "ARGC", "ARGV", "ENVIRON"].contains name

private def escape : Char → Except String Char
  | 't' => .ok '\t'
  | 'r' => .ok '\r'
  | 'n' => .ok '\n'
  | '\\' => .ok '\\'
  | '"' => .ok '"'
  | _ => .error "unsupported escape"

private def assignment (raw : String) : Except String (String × Value) := do
  let (key, suffix) := raw.toList.span (· != '=')
  let name := String.ofList key
  unless scalar name && !suffix.isEmpty do throw "expected a variable assignment"
  let mut value := ""
  let mut escaped := false
  for c in suffix.tail do
    if escaped then
      value := value.push (← escape c)
      escaped := false
    else if c == '\\' then escaped := true
    else value := value.push c
  if escaped then throw "unfinished escape"
  return (name, .input value.toUTF8)

structure Options where
  separator : UInt8
  source : Source
  files : List String
  vars : Vars

open scoped TextApplet in
def options (args : List String) : Except String Options := do
  let opts ← cli% args ["-F" : required, "-f" : required, "-v" : required]
  let sep := opts.get "-F" " "
  let [separator] := (if sep == "\\t" then "\t" else sep).toUTF8.toList
    | throw "expected a single-byte field separator"
  -- The option parser stores the latest assignments first, as lookup expects.
  let vars ← (opts.options.filter (·.1 == "-v")).mapM (fun pair => assignment pair.2)
  if opts.options.any (fun p => p.1 == "-f") then
    return ⟨separator, .file (opts.get "-f" ""), opts.operands, vars⟩
  let program :: inputs := opts.operands | throw "missing program"
  return ⟨separator, .script program, inputs, vars⟩

/-- Keep each quoted string or regular expression in one token, tagged with
its opening delimiter. Punctuation in either literal is data. -/
private def tokens (script : String) : Except String (List String) := do
  let mut out := #[]
  let mut word := ""
  let mut delimiter : Option Char := none
  let mut escaped := false
  for c in script.toList do
    if let some delim := delimiter then
      if escaped then
        -- Preserve ERE escapes for the regex compiler, except an escaped delimiter.
        if delim == '/' && c == '/' then word := word.push c
        else if delim == '/' && !"nrt".contains c then word := (word.push '\\').push c
        else word := word.push (← escape c)
        escaped := false
      else if c == '\\' then escaped := true
      else if c == delim then
        out := out.push word
        word := ""
        delimiter := none
      else if c == '\n' then throw "newline in literal"
      else word := word.push c
    else if c.isAlphanum || c == '_' || c == '.' then word := word.push c
    else
      if !word.isEmpty then
        out := out.push word
        word := ""
      if c == '"' || c == '/' then
        word := String.singleton c
        delimiter := some c
      else if c == '\n' then out := out.push ";"
      else if !isAsciiSpace c then out := out.push (String.singleton c)
  if delimiter.isSome then throw "unterminated literal"
  if !word.isEmpty then out := out.push word
  return out.toList

private def atom (word : String) : Except String Item := do
  match word with
  | "NF" => return .nf
  | "NR" => return .nr
  | "FNR" => return .fnr
  | "FILENAME" => return .filename
  | _ =>
    if word.startsWith "\"" then return .literal (.text (word.drop 1).copy.toUTF8)
    if scalar word then return .lookup word
    let some d := parseDecimal word | throw "expected a scalar expression"
    return .literal (.number d)

/-- Parse a scalar or a left-associative sum. The suffix belongs to the
enclosing call, comparison or statement. Only nested calls consume depth. -/
private def expr (input : List String) (sum : Bool) :
    Nat → Except String (Item × List String)
  | 0 => .error "expression nested too deeply"
  | depth + 1 => do
    let (first, rest) ← match input with
      | [] => throw "missing expression"
      | "$" :: "NF" :: tail => pure (Item.finalColumn, tail)
      | "$" :: n :: tail => do pure (.column (← TextApplet.parseNatural n), tail)
      | "(" :: tail => do
        let (arg, ")" :: more) ← expr tail true depth | throw "expected closing parenthesis"
        pure (arg, more)
      | "-" :: tail => do
        let (arg, more) ← expr tail false depth
        pure (.minus (.literal (.number { value := 0, scale := 0 })) arg, more)
      | name :: "(" :: tail => do
        let (arg, ")" :: more) ← expr tail true depth | throw "expected closing parenthesis"
        match name with
        | "length" => pure (.length arg, more)
        | "toupper" => pure (.upper arg, more)
        | _ => throw "unsupported function"
      | word :: tail => do pure ((← atom word), tail)
    if !sum then return (first, rest)
    let mut result := first
    let mut suffix := rest
    for _ in rest do
      let op :: tail := suffix | break
      unless op == "+" || op == "-" do break
      let (right, more) ← expr tail false depth
      result := if op == "+" then .plus result right else .minus result right
      suffix := more
    return (result, suffix)

private def maxExpressionDepth : Nat := 128

private def expression (input : List String) : Except String Item := do
  let (item, []) ← expr input true maxExpressionDepth | throw "unexpected token"
  return item

private def regex (token : String) : Except String PosixRegex.Program := do
  unless token.startsWith "/" do throw "expected a regular expression literal"
  PosixRegex.compile (token.drop 1).copy true false

private def condition (input : List String) : Except String Condition := do
  if input.isEmpty then return .always
  if let [token] := input then
    if token.startsWith "/" then return .regex (.column 0) (← regex token) false
  let (left, rest) ← expr input true maxExpressionDepth
  match rest with
  | [] => return .truthy left
  | ["~", pattern] => return .regex left (← regex pattern) false
  | ["!", "~", pattern] => return .regex left (← regex pattern) true
  | "=" :: "=" :: rhs => return .relation left (← expression rhs) (· == .eq)
  | "!" :: "=" :: rhs => return .relation left (← expression rhs) (· != .eq)
  | ">" :: "=" :: rhs => return .relation left (← expression rhs) (· != .lt)
  | "<" :: "=" :: rhs => return .relation left (← expression rhs) (· != .gt)
  | ">" :: rhs => return .relation left (← expression rhs) (· == .gt)
  | "<" :: rhs => return .relation left (← expression rhs) (· == .lt)
  | _ => throw "unsupported condition"

private def quoted (token : String) : Except String String :=
  if token.startsWith "\"" then .ok (token.drop 1).copy else .error "expected a string literal"

/-- Reject oversize widths as soon as a decimal digit takes them past the limit. -/
private def extendWidth (width : Nat) (digit : Char) : Except String Nat :=
  let next := width * 10 + (digit.toNat - '0'.toNat)
  if next > TextApplet.maxLayoutDimension then .error "printf width out of range" else .ok next

/-- Bind the arguments to conversions before any input or output. -/
private def parseFormat (format : String) (args : List Item) : Except String (Array FormatPart) := do
  let mut parts := #[]
  let mut remaining := args
  let mut text := ""
  let mut conversion := false
  let mut width := 0
  let mut zeroPad := false
  for c in format.toList do
    if !conversion then
      if c == '%' then conversion := true else text := text.push c
    else if c == '%' && width == 0 && !zeroPad then
      text := text.push '%'
      conversion := false
    else if c.isDigit then
      if width == 0 && c == '0' then zeroPad := true
      width ← extendWidth width c
    else
      if !text.isEmpty then
        parts := parts.push (FormatPart.literal text.toUTF8)
        text := ""
      let arg :: rest := remaining | throw "missing printf argument"
      remaining := rest
      match c with
      | 'd' | 'i' => parts := parts.push (.decimal arg width zeroPad)
      | 's' => parts := parts.push (.string arg width)
      | _ => throw "unsupported printf conversion"
      conversion := false
      width := 0
      zeroPad := false
  if conversion then throw "incomplete printf conversion"
  unless remaining.isEmpty do throw "extra printf argument"
  if !text.isEmpty then parts := parts.push (.literal text.toUTF8)
  return parts

private def statement (input : List String) : Except String Statement := do
  let name :: rest := input | throw "expected a statement"
  if name == "print" then
    if rest.isEmpty then return .print []
    return .print (← (rest.splitOn ",").mapM expression)
  if name == "printf" then
    let [fmt] :: args := rest.splitOn "," | throw "expected a printf format"
    return .printf (← parseFormat (← quoted fmt) (← args.mapM expression))
  if name == "gsub" then
    match rest with
    | ["(", pattern, ",", replacement, ")"]
    | ["(", pattern, ",", replacement, ",", "$", "0", ")"] =>
      return .substitute (← substitution (← regex pattern) (← quoted replacement))
    | _ => throw "expected a regex and quoted gsub replacement"
  unless scalar name do throw "expected a variable"
  match rest with
  | "=" :: rhs => return .assign name (← expression rhs)
  | "+" :: "=" :: rhs => return .assign name (.plus (.lookup name) (← expression rhs))
  | "-" :: "=" :: rhs => return .assign name (.minus (.lookup name) (← expression rhs))
  | ["+", "+"] => return .assign name (.plus (.lookup name) (.literal (.number { value := 1, scale := 0 })))
  | _ => throw "expected an assignment or print"

def parseProgram (script : String) : Except String Program := do
  let blocks := (← tokens script).splitOn "}"
  unless blocks.length > 1 && (blocks.getLast?.getD []).all (· == ";") do
    throw "expected a complete action"
  let mut program : Program := {}
  for block in blocks.dropLast do
    let [pattern, body] := (block.dropWhile (· == ";")).splitOn "{"
      | throw "expected one opening brace"
    let actions ← ((body.splitOn ";").filter (!·.isEmpty)).mapM statement
    match pattern with
    | ["BEGIN"] => program := { program with initial := program.initial ++ actions }
    | ["END"] => program := { program with ending := some (program.ending.getD [] ++ actions) }
    | _ =>
      if program.rule.isSome then throw "expected one record rule"
      program := { program with rule := some ((← condition pattern), actions) }
  return program

#guard ((options ["-F\\t", "-f", "code", "--", "-x"]).toOption.map
  (fun o => (o.separator, o.source, o.files))) == some (9, .file "code", ["-x"])
#guard (options ["-F::", "{print}"]).toOption.isNone
#guard (options ["-v", "9bad=x", "{print}"]).toOption.isNone
#guard (parseProgram "{printNR}").toOption.isNone
#guard (parseProgram "{print $1,}").toOption.isNone
#guard (parseProgram "{print $1} {print}").toOption.isNone
#guard (parseProgram "BEGIN {print 1} END {s += }").toOption.isNone

#guard match parseProgram "NR == 2 {print $2, $NF;}" with
  | .ok p =>
    let cols := fields "a::b".toUTF8 ':'.toNat.toUInt8
    (p.step { nr := 2, fnr := 1, cols }).2 == " b\n".toUTF8
  | _ => false
#guard match parseProgram "NF {print}", parseProgram "{print $NF}" with
  | .ok select, .ok last =>
    let row : State := { line := " \t".toUTF8 }
    (select.step row).2.isEmpty && (last.step row).2 == " \t\n".toUTF8
  | _, _ => false
#guard match parseProgram "BEGIN {s = 0.25} NR>1 {s += $2} END {print s}" with
  | .ok p =>
    let (initial, _) := execute {} p.initial
    let (first, _) := p.step (initial.next "x 99".toUTF8)
    let (last, _) := p.step (first.next "y 3.5".toUTF8)
    (execute last (p.ending.getD [])).2 == "3.75\n".toUTF8
  | _ => false
#guard match options ["-vx=old", "-v", "x=A=B", "BEGIN {print x}"] with
  | .ok opts => (execute { vars := opts.vars } [.print [.lookup "x"]]).2 == "A=B\n".toUTF8
  | _ => false

#guard match parseProgram "/abc/ {print toupper($1)}" with
  | .ok p => (p.step (State.next {} "xabc:3 1".toUTF8)).2 == "XABC:3\n".toUTF8
  | _ => false
#guard match parseProgram "{gsub(/:+/, \" \"); print NF, $2}" with
  | .ok p => (p.step (State.next {} "a::b".toUTF8)).2 == "2 b\n".toUTF8
  | _ => false
#guard match parseProgram "{printf \"%03d:%s%%\", NR, $1}" with
  | .ok p => (p.step (State.next {} "a".toUTF8)).2 == "001:a%".toUTF8
  | _ => false
#guard (parseProgram "/[/ {print}").toOption.isNone
#guard (parseProgram "{printf \"%s %s\", NR}").toOption.isNone
#guard (parseFormat "%1048576s" [.nr]).toOption.isSome
#guard (parseFormat "%1048577s" [.nr]).toOption.isNone

end Lutils.Awk
