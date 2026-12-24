import Lutils.Shared.Common

namespace Lutils


private def xargsWords (s : String) : Except String (List String) := do
  let mut quote : Option Char := none
  let mut escaped := false
  let mut started := false
  let mut words := []
  let mut word := ""
  for c in s.toList do
    if escaped then
      word := word.push c
      escaped := false
    else if let some q := quote then
      if c == q then quote := none else word := word.push c
    else if isAsciiSpace c then
      if started then words := word :: words
      word := ""
      started := false
    else
      started := true
      if c == '\\' then escaped := true
      else if c == '\'' || c == '"' then quote := some c
      else word := word.push c
  if escaped || quote.isSome then throw "unterminated argument"
  if started then words := word :: words
  return words.reverse

private def runBatch (cmd : String) (args : List String) : IO UInt32 := do
  if cmd.isEmpty then
    IO.println (" ".intercalate args)
    return exitOk
  let child ← IO.Process.spawn { cmd, args := args.toArray, stdin := .null }
  let code ← child.wait
  return if code == 0 then 0 else if code == 255 then 124 else 123

/-- Run `xargs [-0|--null] [-r|--no-run-if-empty] [-n N | --max-args=N | -I STRING] [--] [COMMAND ...]`.
The batch size counts input arguments only. -/
def runXargs : Applet := fun prog args => do
  let mut rest := args
  let mut nullSep := false
  let mut skipEmpty := false
  let mut limit : Option Nat := none
  let mut replace : Option String := none
  while !rest.isEmpty do
    match rest with
    | "--help" :: _ =>
        return ← helpAndExit prog "xargs [-0|--null] [-r|--no-run-if-empty] [-n N | --max-args=N | -I STRING] [--] [COMMAND ...]"
    | "--version" :: _ => return ← versionAndExit prog
    | "--" :: more =>
        rest := more
        break
    | "-0" :: more | "--null" :: more =>
        nullSep := true
        rest := more
    | "-r" :: more | "--no-run-if-empty" :: more =>
        skipEmpty := true
        rest := more
    | "-n" :: count :: more | "--max-args" :: count :: more =>
        let some n := count.toNat? | do
          reportError prog "expected positive group size"
          return exitFail
        if n == 0 then
          reportError prog "group size must be positive"
          return exitFail
        limit := some n
        rest := more
    | "-I" :: marker :: more =>
        if marker.isEmpty then
          reportError prog "empty replacement string"
          return exitFail
        replace := some marker
        rest := more
    | opt :: more =>
        if opt.startsWith "--max-args=" then
          rest := "-n" :: (opt.drop "--max-args=".length).copy :: more
          continue
        if opt.startsWith "-" then
          reportError prog s!"unsupported option '{opt}'"
          return exitFail
        break
    | [] => break
  if replace.isSome && limit.isSome then
    reportError prog "combine only one of -I and -n"
    return exitFail
  let cmd := rest.headD ""
  let fixed := rest.drop 1
  try
    let some s := String.fromUTF8? (← readStdinBytes) | throw (IO.userError "expected UTF-8 input")
    let mut items ← if nullSep then
        let parts := s.splitOn "\x00"
        pure (if s.isEmpty || s.endsWith "\x00" then parts.dropLast else parts)
      else if replace.isSome then pure ((s.splitOn "\n").filter (!·.isEmpty))
      else match xargsWords s with
        | .ok ws => pure ws
        | .error message => throw (IO.userError message)
    if items.isEmpty then
      if skipEmpty || replace.isSome then return exitOk
      return ← runBatch cmd fixed
    let count := if replace.isSome then 1 else limit.getD items.length
    let mut status := exitOk
    while !items.isEmpty do
      let argv := match replace with
        | some marker => fixed.map fun arg => arg.replace marker (items.headD "")
        | none => fixed ++ items.take count
      let code ← runBatch cmd argv
      if code == 124 then return code
      if code != 0 then status := code
      items := items.drop count
    return status
  catch e =>
    reportError prog (describeError e)
    if let .noFileOrDirectory .. := e then return 127
    return exitFail

/-- Multicall registration for `xargs`. -/
abbrev XargsApplet := AppletTag "xargs" runXargs

end Lutils
