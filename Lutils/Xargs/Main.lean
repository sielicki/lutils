-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils

/-- Explicit delimiters bypass quote and whitespace parsing. The input and
arguments are UTF-8 strings, so a single-byte delimiter must be ASCII. -/
private def xargsDelimiter (raw : String) : Option String := do
  if raw.utf8ByteSize == 1 && raw != "\\" then return raw
  match raw with
  | "\\\\" => return "\\"
  | "\\a" => return "\x07"
  | "\\b" => return "\x08"
  | "\\f" => return "\x0c"
  | "\\n" => return "\n"
  | "\\r" => return "\r"
  | "\\t" => return "\t"
  | "\\v" => return "\x0b"
  | _ =>
    let '\\' :: rest := raw.toList | none
    let (base, digits) := match rest with
      | 'x' :: tail => (16, tail)
      | _ => (8, rest)
    if digits.isEmpty then none
    let mut value := 0
    for c in digits do
      let digit := "0123456789abcdef".toList.idxOf c.toLower
      if digit >= base then none
      value := value * base + digit
      if value >= 128 then none
    return String.singleton (Char.ofNat value)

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

private abbrev Worker := IO.Process.Child { stdin := .null }

private def childStatus (status code : UInt32) : UInt32 :=
  if code == 255 then 124 else if code == 0 then status else max status 123

private def drain (active : List Worker) (status : UInt32) : IO UInt32 := do
  let mut result := status
  for child in active do result := childStatus result (← child.wait)
  return result

/-- Wait for any available slot. Waiting on the oldest child alone can
deadlock a batch whose worker is waiting for the next item to start. -/
private def awaitSlot (active : List Worker) (jobs : Nat) (status : UInt32) :
    IO (List Worker × UInt32) := do
  if jobs == 1 then return ([], ← drain active status)
  let mut result := status
  let mut live := active
  repeat
    let mut pending := []
    for child in live do
      if let some code ← child.tryWait then
        result := childStatus result code
      else pending := child :: pending
    live := pending
    if jobs == 0 || live.length < jobs || result == 124 then break
    IO.sleep 2
  return (live, result)

private def runBatches (cmd : String) (fixed items : List String)
    (replace : Option String) (limit : Option Nat) (jobs : Nat) : IO UInt32 := do
  let count := if replace.isSome then 1 else limit.getD items.length
  let mut remaining := items
  let mut status := exitOk
  let mut active : List Worker := []
  repeat
    let (ready, code) ← awaitSlot active jobs status
    active := ready
    status := code
    if status == 124 then break
    let argv := match replace with
      | some marker => fixed.map fun arg => arg.replace marker (remaining.headD "")
      | none => fixed ++ remaining.take count
    if cmd.isEmpty then
      IO.println (" ".intercalate argv)
    else
      let spawn := IO.Process.spawn { cmd, args := argv.toArray, stdin := .null }
      match ← spawn.toBaseIO with
      | .ok child => active := child :: active
      | .error err =>
        discard (drain active status)
        throw err
    remaining := remaining.drop count
    if remaining.isEmpty then break
  drain active status

/-- Split a cluster only while parsing options. Everything after a short
option that takes a value belongs to that value, including punctuation. -/
private def expandShort (opt : String) : Option (List String) := do
  let '-' :: flag :: tail := opt.toList | none
  if tail.isEmpty then none
  let value := String.ofList tail
  let key := "-" ++ String.singleton flag
  match flag with
  | '0' | 'r' => some [key, "-" ++ value]
  | 'n' | 'P' | 'I' | 'd' => some [key, value]
  | _ => none

/-- Run xargs with configurable batch size and parallelism.
The batch size counts input arguments only. -/
def runXargs : Applet := fun prog args => do
  let mut rest := args
  let mut delimiter : Option String := none
  let mut skipEmpty := false
  let mut jobs := 1
  let mut limit : Option Nat := none
  let mut replace : Option String := none
  while !rest.isEmpty do
    match rest with
    | "--help" :: _ =>
        return ← helpAndExit prog "xargs [-0|--null|-d DELIM|--delimiter=DELIM] [-r|--no-run-if-empty] [-P N|--max-procs=N] [-n N | --max-args=N | -I STRING] [--] [COMMAND ...]"
    | "--version" :: _ => return ← versionAndExit prog
    | "--" :: more =>
        rest := more
        break
    | "-0" :: more | "--null" :: more =>
        delimiter := some "\x00"
        rest := more
    | "-d" :: raw :: more | "--delimiter" :: raw :: more =>
        let some sep := xargsDelimiter raw | do
          reportError prog "expected a single ASCII delimiter or escape"
          return exitFail
        delimiter := some sep
        rest := more
    | "-r" :: more | "--no-run-if-empty" :: more =>
        skipEmpty := true
        rest := more
    | "-P" :: count :: more | "--max-procs" :: count :: more =>
        let some n := count.toNat? | do
          reportError prog "expected nonnegative process count"
          return exitFail
        jobs := n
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
    | "--replace" :: more =>
        replace := some "{}"
        rest := more
    | "-I" :: marker :: more =>
        if marker.isEmpty then
          reportError prog "empty replacement string"
          return exitFail
        replace := some marker
        rest := more
    | opt :: more =>
        if let some flags := expandShort opt then
          rest := flags ++ more
          continue
        if opt.startsWith "--delimiter=" then
          rest := "-d" :: (opt.drop "--delimiter=".length).copy :: more
          continue
        if opt.startsWith "--max-procs=" then
          rest := "-P" :: (opt.drop "--max-procs=".length).copy :: more
          continue
        if opt.startsWith "--replace=" then
          rest := "-I" :: (opt.drop "--replace=".length).copy :: more
          continue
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
    if delimiter != some "\x00" && s.contains '\x00' then
      throw (IO.userError "NUL in input argument; use -0 for NUL-separated input")
    let items ← if let some sep := delimiter then
        let parts := s.splitOn sep
        pure (if s.isEmpty || s.endsWith sep then parts.dropLast else parts)
      else if replace.isSome then pure ((s.splitOn "\n").filter (!·.isEmpty))
      else match xargsWords s with
        | .ok ws => pure ws
        | .error message => throw (IO.userError message)
    if items.isEmpty && (skipEmpty || replace.isSome) then return exitOk
    runBatches cmd fixed items replace limit jobs
  catch e =>
    reportError prog (describeError e)
    if let .noFileOrDirectory .. := e then return 127
    if let .permissionDenied .. := e then return 126
    return exitFail

/-- Standalone entry point for `xargs`. -/
abbrev XargsApplet := AppletTag "xargs" runXargs

end Lutils
