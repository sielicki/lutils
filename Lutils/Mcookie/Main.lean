-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils

/-- Parse an unsigned seed-file limit, checking the 64-bit bound before and
after scaling. Bare units and iB use powers of 1024, B uses powers of 1000. -/
private def cookieSize (raw : String) : Except String Nat := do
  let invalid := "Invalid argument"
  let overflow := "Numerical result out of range"
  let chars := raw.toList.dropWhile isAsciiSpace
  let chars := if chars.head? == some '+' then chars.drop 1 else chars
  let (radix, body) : Nat × List Char := match chars with
    | '0' :: 'x' :: rest | '0' :: 'X' :: rest => (16, rest)
    | '0' :: _ => (8, chars)
    | _ => (10, chars)
  let alphabet := "0123456789abcdef".toList
  let (digits, rest) := body.span fun c => alphabet.idxOf c.toLower < radix
  if digits.isEmpty then throw invalid
  let mut value := 0
  for c in digits do
    value := value * radix + alphabet.idxOf c.toLower
    if value >= UInt64.size then throw overflow
  if rest.isEmpty then return value
  let (fraction, unit) := match rest with
    | '.' :: tail => tail.span Char.isDigit
    | _ => ([], rest)
  let letter :: ending := unit | throw invalid
  let some power := "kmgtpezy".toList.idxOf? letter.toLower | throw invalid
  let base : Nat ← match ending with
    | [] | ['i', 'B'] | ['i', 'b'] => pure 1024
    | ['B'] | ['b'] => pure 1000
    | _ => throw invalid
  let scale := base ^ (power + 1)
  -- Bound intermediate numbers even for arbitrarily long fractional parts.
  let significant := fraction.dropWhile (· == '0')
  if significant.length > 20 then throw overflow
  let frac := (String.ofList significant).toNat?.getD 0
  if frac >= UInt64.size then throw overflow
  let numerator := frac * scale
  let extra := if fraction.length > (toString numerator).length then 0
    else numerator / 10 ^ fraction.length
  let total := value * scale + extra
  if total >= UInt64.size then throw overflow
  return total

private def cookieOptionError (prog message : String) : IO UInt32 := do
  reportError prog message
  IO.eprintln s!"Try '{prog} --help' for more information."
  return exitFail

/-- The size limit applies only to seed files. Without a file, validate it
and warn for a nonzero limit, keeping the full 128-bit cookie. -/
def runMcookie : Applet := fun prog args => do
  let usage := "mcookie [-v | --verbose] [-m SIZE | --max-size SIZE]"
  let mut verbose := false
  let mut maxSize := 0
  let mut rest := args
  while !rest.isEmpty do
    let mut arg := rest.headD ""
    rest := rest.drop 1
    if arg == "--" && rest.isEmpty then break
    if arg == "--" || arg == "-" || !arg.startsWith "-" then
      reportError prog "unexpected operand"
      return exitFail
    if arg == "--verbose" then
      verbose := true
      continue
    if !arg.startsWith "--" then
      let (flags, tail) := (arg.toList.drop 1).span (· == 'v')
      if !flags.isEmpty then verbose := true
      if tail.isEmpty then continue
      if tail.head? == some '-' then
        return ← cookieOptionError prog "invalid option -- '-'"
      arg := "-" ++ String.ofList tail
    if arg == "--help" || arg == "-h" then return ← helpAndExit prog usage
    if arg == "--version" || arg == "-V" then return ← versionAndExit prog
    let mut raw := ""
    if arg == "--max-size" || arg == "-m" then
      let next :: tail := rest | do
        let msg := if arg == "-m" then "option requires an argument -- 'm'"
          else "option '--max-size' requires an argument"
        return ← cookieOptionError prog msg
      raw := next
      rest := tail
    else if arg.startsWith "--max-size=" then
      raw := (arg.drop "--max-size=".length).copy
    else if arg.startsWith "-m" then
      raw := (arg.drop 2).copy
    else if arg.startsWith "--verbose=" then
      return ← cookieOptionError prog "option '--verbose' doesn't allow an argument"
    else if arg.startsWith "--" then
      return ← cookieOptionError prog s!"unrecognized option '{arg}'"
    else
      return ← cookieOptionError prog s!"invalid option -- '{(arg.drop 1).take 1}'"
    match cookieSize raw with
    | .ok size => maxSize := size
    | .error reason =>
      reportError prog s!"failed to parse length: '{raw}': {reason}"
      return exitFail
  if maxSize != 0 then
    reportError prog "--max-size ignored when used without --file"
  try
    let device := "/dev/urandom"
    let h ← IO.FS.Handle.mk device .read
    let bytes ← h.read 16
    unless bytes.size == 16 do throw (IO.userError s!"short read from {device}")
    if verbose then
      IO.eprintln s!"Got {bytes.size} bytes from {device}"
    IO.println (hexEncode bytes)
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `mcookie`. -/
abbrev McookieApplet := AppletTag "mcookie" runMcookie

end Lutils
