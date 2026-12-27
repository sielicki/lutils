-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

/-- Procps intervals are decimal seconds with either radix character. Validate the
entire argument before rounding to milliseconds or allowing a command to run. -/
private def watchInterval (s : String) (reason : String := "failed to parse argument") : IO Nat := do
  let (negative, digits) := match s.toList.dropWhile isAsciiSpace with
    | '-' :: rest => (true, rest)
    | '+' :: rest => (false, rest)
    | rest => (false, rest)
  let (whole, rest) := digits.span Char.isDigit
  let fraction : List Char ← match rest with
    | [] => pure []
    | '.' :: tail | ',' :: tail => pure tail
    | _ => throw (IO.userError s!"{reason}: '{s}': Invalid argument")
  if (whole.isEmpty && fraction.isEmpty) || !fraction.all Char.isDigit then
    throw (IO.userError s!"{reason}: '{s}'")
  if negative then return 100
  -- Clamp to procps' 31-day maximum while accumulating long inputs.
  let maxSeconds : Nat := 31 * 24 * 60 * 60
  let seconds := whole.foldl (fun n c => min maxSeconds (n * 10 + (c.toNat - '0'.toNat))) 0
  let padded := (fraction.take 4 ++ ['0', '0', '0', '0']).take 4
  let tenthsMs := (String.ofList padded).toNat?.getD 0
  return max 100 (min (maxSeconds * 1000) (seconds * 1000 + (tenthsMs + 5) / 10))

/-- `watch [-e|--errexit] [-x] [-t] [-n SECONDS] [--count N] COMMAND [ARG...]` repeats a
command directly. With `-e`, return the first nonzero child status without prompting. -/
def runWatch : Applet := linuxApplet "watch [-e|--errexit] [-x] [-t] [-n SECONDS] [--count N] COMMAND [ARG...]" fun args => do
  let mut rest := args
  let mut interval := 2000
  if let some delay ← IO.getEnv "WATCH_INTERVAL" then
    interval ← watchInterval delay "Could not parse interval from WATCH_INTERVAL"
  let mut limit := none
  let mut title := true
  let mut exitOnError := false
  repeat
    match rest with
    | "--" :: tail => rest := tail; break
    | "-e" :: tail | "--errexit" :: tail => exitOnError := true; rest := tail
    | "-x" :: tail | "--exec" :: tail => rest := tail
    | "-t" :: tail | "--no-title" :: tail => title := false; rest := tail
    | "-n" :: delay :: tail | "--interval" :: delay :: tail =>
        interval ← watchInterval delay
        rest := tail
    | "--count" :: n :: tail =>
        let count ← number n
        if count == 0 then usageError
        limit := some count
        rest := tail
    | arg :: tail =>
        if arg.startsWith "--interval=" then
          interval ← watchInterval (arg.drop "--interval=".length).copy
        else if arg.startsWith "-n" && arg != "-n" then
          interval ← watchInterval (arg.drop 2).copy
        else if arg.startsWith "-" then usageError
        else break
        rest := tail
    | [] => usageError
  let cmd :: params := rest | usageError
  let mut count := 0
  repeat
    if title then putStr s!"Every {interval}ms: {cmd}\n"
    let child ← IO.Process.spawn { cmd := cmd, args := params.toArray }
    let code ← child.wait
    if exitOnError && code != exitOk then return code
    count := count + 1
    if limit == some count then return code
    IO.sleep interval.toUInt32

abbrev WatchApplet := AppletTag "watch" runWatch

end Lutils
