-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli
import Lutils.Shared.Common

namespace Lutils
namespace Getopt

private inductive Command where
  | probe
  | scan (spec : String) (params : List String) (opts : TextApplet.Args)

open scoped TextApplet in
private def parse (args : List String) : Except String Command := do
  let first :: other := args | throw "missing optstring argument"
  -- The traditional invocation places the option string first and disables quoting.
  if !first.startsWith "-" then
    return .scan (first.dropWhile (· == '+')).copy other { flags := ["-u"] }
  let opts ← cli% args ["-q", "-Q", "-T", "-u", "-o" : required, "-n" : required, "-s" : required]
  if opts.has "-T" then return .probe
  unless ["sh", "bash"].contains (opts.get "-s" "sh") do throw "unsupported shell"
  if let some spec := opts.options.lookup "-o" then
    return .scan spec opts.operands opts
  let spec :: params := opts.operands | throw "missing optstring argument"
  return .scan spec params opts

private def getoptWord (unquoted : Bool) (value : String) : String :=
  if unquoted then value else "'" ++ value.replace "'" "'\\''" ++ "'"

private inductive OptionValue where
  | flag | required | optional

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

/-- Report errors as they occur and keep scanning for valid options. -/
@[specialize] private def scan [Monad m] (report : String → m Unit)
    (spec : String) (args : List String) (opts : TextApplet.Args) :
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
      if !silent then report s!"unrecognized option '{arg}'"
      code := exitFail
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
  | .ok (.scan spec args opts) => spec == "ab:" && args == ["-a"] && opts.has "-u"
  | _ => false
#guard match parse ["-sbad", "-T"] with
  | .ok .probe => true
  | _ => false
#guard (parse ["-T", "-o"]).toOption.isNone
#guard match parse ["-sbad"] with
  | .error msg => msg == "unsupported shell"
  | _ => false
#guard match parse ["-o", "a", "-ob:", "--", "-b", "--"] with
  | .ok (.scan spec args _) => spec == "b:" && args == ["-b", "--"]
  | _ => false

private def checkScan (spec : String) (args : List String) (flags : List String := []) :
    (UInt32 × Option (List String)) × Array String :=
  let collect (msg : String) : StateM (Array String) Unit := modify (·.push msg)
  (scan collect spec args { flags }).run #[]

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
  if let some code ← handleMetaFlags prog "getopt [-qQuT] [-n NAME] -o OPTSTRING -- PARAMS..."
      (args.take 1) then return code
  try
    match ← IO.ofExcept (Getopt.parse args) with
    | .probe => return 4
    | .scan spec params opts =>
      let report := reportError (opts.get "-n" "getopt")
      let (code, output) ← Getopt.scan report spec params opts
      if let some words := output then IO.println (" " ++ " ".intercalate words)
      return code
  catch e =>
    reportError prog (describeError e)
    return exitFail

abbrev GetoptApplet := AppletTag "getopt" runGetopt

end Lutils
