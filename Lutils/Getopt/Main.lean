-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

private def getoptWord (unquoted : Bool) (value : String) : String :=
  if unquoted then value else "'" ++ value.replace "'" "'\\''" ++ "'"

private inductive OptionValue where
  | flag | required | optional

private def optionValue? (spec : List Char) (key : Char) : Option OptionValue :=
  match spec.dropWhile (· != key) with
  | [] => none
  | _ :: ':' :: ':' :: _ => some .optional
  | _ :: ':' :: _ => some .required
  | _ => some .flag

private def parseShortOptions (spec : String) (args : List String) (opts : TextApplet.Args) :
    IO UInt32 := do
  let quoteWord := getoptWord (opts.has "-u")
  let stopEarly := spec.startsWith "+"
  let keys := if stopEarly then spec.toList.tail else spec.toList
  let silent := opts.has "-q" || keys.head? == some ':'
  let program := opts.get "-n" "getopt"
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
      if !silent then reportError program s!"unrecognized option '{arg}'"
      code := exitFail
      continue
    let mut cluster := arg.toList.tail
    while !cluster.isEmpty do
      let key :: tail := cluster | break
      cluster := tail
      -- Flags are emitted unquoted, so restrict the supported short keys.
      let kind := if key.isAlphanum then optionValue? keys key else none
      let some kind := kind | do
        if !silent then reportError program s!"invalid option -- '{key}'"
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
              if !silent then reportError program s!"option requires an argument -- '{key}'"
              code := exitFail
              break
            value := next
            rest := following
        output := (output.push flag).push (quoteWord value)
  unless opts.has "-Q" do
    output := output.push "--"
    for arg in operands.toList ++ rest do output := output.push (quoteWord arg)
    IO.println (" " ++ " ".intercalate output.toList)
  return code

def runGetopt : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "getopt [-qQuT] [-n NAME] -o OPTSTRING -- PARAMS..."
      (args.take 1) then return code
  try
    let first :: other := args | throw (IO.userError "missing optstring argument")
    -- The traditional invocation places the option string first and disables quoting.
    if !first.startsWith "-" then
      return ← parseShortOptions (first.dropWhile (· == '+')).copy other { flags := ["-u"] }
    let opts ← TextApplet.parse args ["-q", "-Q", "-T", "-u"] ["-o", "-n", "-s"]
    if opts.has "-T" then return 4
    unless ["sh", "bash"].contains (opts.get "-s" "sh") do
      throw (IO.userError "unsupported shell")
    if let some (_, spec) := opts.options.find? (fun kv => kv.1 == "-o") then
      return ← parseShortOptions spec opts.operands opts
    let spec :: params := opts.operands | throw (IO.userError "missing optstring argument")
    parseShortOptions spec params opts
  catch e =>
    reportError prog (describeError e)
    return exitFail

abbrev GetoptApplet := AppletTag "getopt" runGetopt

end Lutils
