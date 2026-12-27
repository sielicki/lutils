-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli
import Lutils.Shared.Common

namespace Lutils
namespace Getopt

private inductive OptionValue where
  | flag | required | optional
  deriving DecidableEq

private structure LongOption where
  flag : String
  kind : OptionValue
  deriving DecidableEq

private def longOptions (opts : TextApplet.Args) : Except String (List LongOption) := do
  let mut options : Array LongOption := #[]
  for (key, spec) in opts.options.reverse do
    if key != "-l" then continue
    for token in spec.splitToList (fun c => ", \t\n".contains c) do
      if token.isEmpty then continue
      let (name, kind) : String × OptionValue :=
        if let some stem := token.dropSuffix? "::" then (stem.copy, .optional)
        else if let some stem := token.dropSuffix? ":" then (stem.copy, .required)
        else (token, .flag)
      if name.isEmpty then throw "empty long option specified"
      -- The option itself is emitted as an unquoted shell word.
      unless name.toList.all (fun c => c.isAlphanum || "-_.".contains c) do
        throw s!"invalid long option: '{name}'"
      options := options.push ⟨"--" ++ name, kind⟩
  return options.toList

private inductive Command where
  | probe
  | scan (spec : String) (params : List String) (opts : TextApplet.Args) (longs : List LongOption)

open scoped TextApplet in
private def parse (args : List String) : Except String Command := do
  let first :: other := args | throw "missing optstring argument"
  -- The traditional invocation places the option string first and disables quoting.
  if !first.startsWith "-" then
    return .scan (first.dropWhile (· == '+')).copy other { flags := ["-u"] } []
  let opts ← cli% args ["-q", "-Q", "-T", "-u", "-o" : required, "-n" : required,
    "-s" : required, "-l" : required]
  let longs ← longOptions opts
  if opts.has "-T" then return .probe
  unless ["sh", "bash"].contains (opts.get "-s" "sh") do throw "unsupported shell"
  if let some spec := opts.options.lookup "-o" then
    return .scan spec opts.operands opts longs
  let spec :: params := opts.operands | throw "missing optstring argument"
  return .scan spec params opts longs

private def getoptWord (unquoted : Bool) (value : String) : String :=
  if unquoted then value else "'" ++ value.replace "'" "'\\''" ++ "'"

private def arity : List Char → OptionValue
  | ':' :: ':' :: _ => .optional
  | ':' :: _ => .required
  | _ => .flag

private def optionValue? (spec : List Char) (key : Char) : Option OptionValue :=
  if key.isAlphanum then
    match spec.dropWhile (· != key) with
    | [] => none
    | _ :: tail => some (arity tail)
  else none

/-- Flags are emitted unquoted. Only alphanumeric keys present in the spec are accepted. -/
private theorem optionValue_accepted (spec : List Char) (key : Char) :
    (optionValue? spec key).isSome = true ↔ key.isAlphanum = true ∧ key ∈ spec := by
  induction spec with
  | nil => simp [optionValue?]
  | cons c cs ih =>
    by_cases h : key = c
    · subst c
      cases valid : key.isAlphanum <;> simp [optionValue?, valid]
    · have skip : optionValue? (c :: cs) key = optionValue? cs key := by
        simp [optionValue?, Ne.symm h]
      rw [skip, ih]
      simp [h]

/-- Prefer exact names. The Linux reference treats abbreviations with the
same argument requirements as aliases for the first match. -/
private def resolveLong (longs : List LongOption) (arg key : String) : Except String LongOption := do
  if let some opt := longs.find? (·.flag == key) then return opt
  let first :: more := longs.filter (·.flag.startsWith key)
    | throw s!"unrecognized option '{arg}'"
  let conflicts := more.filter (·.kind != first.kind)
  if conflicts.isEmpty then return first
  let names := (first :: conflicts).map fun option => s!"'{option.flag}'"
  throw s!"option '{arg}' is ambiguous; possibilities: {" ".intercalate names}"

private def longValue (flag : String) (kind : OptionValue) (attached : Option String)
    (args : List String) : Except String (Option String × List String) :=
  match kind, attached with
  | .flag, none => .ok (none, args)
  | .flag, some _ => .error s!"option '{flag}' doesn't allow an argument"
  | .optional, value => .ok (some (value.getD ""), args)
  | .required, some value => .ok (some value, args)
  | .required, none =>
    match args with
    | [] => .error s!"option '{flag}' requires an argument"
    | value :: rest => .ok (some value, rest)

/-- Only a required argument without an equals sign consumes the next word. -/
private theorem longValue_rest (flag : String) (kind : OptionValue) (attached value : Option String)
    (args rest : List String) (h : longValue flag kind attached args = .ok (value, rest)) :
    args = if kind = .required ∧ attached = none then value.toList ++ rest else rest := by
  cases kind <;> cases attached <;> cases args <;> cases h <;> rfl

private def readLong (longs : List LongOption) (arg : String) (args : List String) :
    Except String (String × Option String × List String) := do
  let key := (arg.takeWhile (· != '=')).copy
  let opt ← resolveLong longs arg key
  let attached := if key == arg then none else some (arg.drop (key.length + 1)).copy
  let (value, rest) ← longValue opt.flag opt.kind attached args
  return (opt.flag, value, rest)

/-- Report errors as they occur and keep scanning for valid options. -/
@[specialize] private def scan [Monad m] (report : String → m Unit)
    (spec : String) (args : List String) (opts : TextApplet.Args) (longs : List LongOption) :
    m (UInt32 × Option (List String)) := do
  let quoteWord := getoptWord (opts.has "-u")
  let stopEarly := spec.startsWith "+"
  let keys := if stopEarly then spec.toList.tail else spec.toList
  let silent := opts.has "-q" || keys.head? == some ':'
  let mut rest := args
  let mut output := #[]
  let mut operands := #[]
  let mut code := exitOk
  while !rest.isEmpty do
    let arg :: more := rest | break
    if arg == "--" then
      rest := more
      break
    if arg == "-" || !arg.startsWith "-" then
      if stopEarly then break
      operands := operands.push arg
      rest := more
      continue
    rest := more
    if arg.startsWith "--" then
      match readLong longs arg rest with
      | .error msg =>
        if !silent then report msg
        code := exitFail
      | .ok (flag, value, following) =>
        output := output.push flag
        if let some v := value then output := output.push (quoteWord v)
        rest := following
      continue
    let mut cluster := arg.toList.tail
    while !cluster.isEmpty do
      let key :: tail := cluster | break
      cluster := tail
      let some kind := optionValue? keys key | do
        if !silent then report s!"invalid option -- '{key}'"
        code := exitFail
        continue
      let flag := "-" ++ String.singleton key
      match kind with
      | .flag => output := output.push flag
      | .optional | .required =>
        let mut value := String.ofList tail
        cluster := []
        if let .required := kind then
          if tail.isEmpty then
            let next :: following := rest | do
              if !silent then report s!"option requires an argument -- '{key}'"
              code := exitFail
              break
            value := next
            rest := following
        output := (output.push flag).push (quoteWord value)
  if opts.has "-Q" then return (code, none)
  output := output.push "--"
  for arg in operands.toList ++ rest do output := output.push (quoteWord arg)
  return (code, some output.toList)

#guard match parse ["++ab:", "-a"] with
  | .ok (.scan spec args opts _) => spec == "ab:" && args == ["-a"] && opts.has "-u"
  | _ => false
#guard match parse ["-sbad", "-T"] with
  | .ok .probe => true
  | _ => false
#guard (parse ["-T", "-o"]).toOption.isNone
#guard match parse ["-sbad"] with
  | .error msg => msg == "unsupported shell"
  | _ => false
#guard match parse ["-o", "a", "-ob:", "--", "-b", "--"] with
  | .ok (.scan spec args _ _) => spec == "b:" && args == ["-b", "--"]
  | _ => false

#guard match parse ["-l", "all, file:", "-lcolor::", "--", "a", "--all"] with
  | .ok (.scan "a" ["--all"] _ longs) =>
    longs == [⟨"--all", .flag⟩, ⟨"--file", .required⟩, ⟨"--color", .optional⟩]
  | _ => false
#guard (parse ["-o", "", "-l", "unsafe;name"]).toOption.isNone
#guard readLong [⟨"--file", .required⟩] "--fi=a=b" ["next"] =
  .ok ("--file", some "a=b", ["next"])
#guard readLong [⟨"--all", .flag⟩, ⟨"--a", .optional⟩] "--a" ["next"] =
  .ok ("--a", some "", ["next"])
#guard readLong [⟨"--file", .required⟩] "--file" [] =
  .error "option '--file' requires an argument"

private def checkScan (spec : String) (args : List String) (flags : List String := []) :
    (UInt32 × Option (List String)) × Array String :=
  let collect (msg : String) : StateM (Array String) Unit := modify (·.push msg)
  (scan collect spec args { flags } []).run #[]

#guard checkScan "ab:c::" ["first", "-ac", "-b", "don't", "", "--", "-a"] ==
  ((exitOk, some ["-a", "-c", "''", "-b", "'don'\\''t'", "--", "'first'", "''", "'-a'"]), #[])
#guard checkScan "a:b::" ["-a", "--", "-bvalue"] ["-u"] ==
  ((exitOk, some ["-a", "--", "-b", "value", "--"]), #[])
#guard checkScan "+a" ["-", "-a"] == ((exitOk, some ["--", "'-'", "'-a'"]), #[])
#guard checkScan "a;b:" ["-;a", "-b"] ==
  ((exitFail, some ["-a", "--"]), #["invalid option -- ';'", "option requires an argument -- 'b'"])
#guard checkScan ":a" ["--bad"] ["-Q"] == ((exitFail, none), #[])

end Getopt

def runGetopt : Applet := fun prog args => do
  let usage := "getopt [-qQuT] [-n NAME] [-l LONGOPTS] -o OPTSTRING -- PARAMS..."
  if let some code ← handleMetaFlags prog usage (args.take 1) then return code
  try
    match ← IO.ofExcept (Getopt.parse args) with
    | .probe => return 4
    | .scan spec params opts longs =>
      let report := reportError (opts.get "-n" "getopt")
      let (code, output) ← Getopt.scan report spec params opts longs
      if let some words := output then IO.println (" " ++ " ".intercalate words)
      return code
  catch e =>
    reportError prog (describeError e)
    return exitFail

abbrev GetoptApplet := AppletTag "getopt" runGetopt

end Lutils
