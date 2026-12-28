-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common
import Lutils.Shared.TimeUnits

namespace Lutils

open Lutils.TimeUnits

@[extern "lu_child_cpu_ms"] private opaque childCpuMs : IO (UInt64 × UInt64)

private def hundredths (ms : Nat) : String :=
  let fraction := ms % millisPerSecond / (millisPerSecond / 100)
  s!"{ms / millisPerSecond}.{padLeft 2 '0' (toString fraction)}"

private def clockTime (ms : Nat) : String :=
  let seconds := ms / millisPerSecond
  let minutes := seconds % secondsPerHour / secondsPerMinute
  if seconds < secondsPerHour then
    let millisPerMinute := secondsPerMinute * millisPerSecond
    s!"{minutes}m {hundredths (ms % millisPerMinute)}s"
  else
    let secs := padLeft 2 '0' (toString (seconds % secondsPerMinute))
    s!"{seconds / secondsPerHour}h {minutes}m {secs}s"

#guard clockTime 3599999 == "59m 59.99s"
#guard clockTime 3600000 == "1h 0m 00s"
#guard clockTime 90061000 == "25h 1m 01s"

private def timeFormat (fmt : String) (argv : List String) (code : UInt32)
    (elapsed user system : Nat) : Option String := do
  let mut out := ""
  let mut escape := false
  for c in fmt.toList do
    if escape then
      let part ← match c with
        | 'C' => some (String.intercalate " " argv)
        | 'x' => some (toString code)
        | 'E' => some (clockTime elapsed)
        | 'e' => some (hundredths elapsed)
        | 'U' => some (hundredths user)
        | 'S' => some (hundredths system)
        | 'u' => some (clockTime user)
        | 'T' => some (clockTime system)
        | '%' => some "%"
        | _ => none
      out := out ++ part
      escape := false
    else if c == '%' then escape := true
    else out := out.push c
  if escape then none else some out

def runTime : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "time [-p | -f FORMAT] COMMAND [ARG]..." (args.take 1) then
    return code
  let (fmt, argv) := match args with
    | "-p" :: rest => ("real %e\nuser %U\nsys %S", rest)
    | "-f" :: format :: rest => (format, rest)
    | _ => ("real\t%E\nuser\t%u\nsys\t%T", args)
  let argv := if argv.head? == some "--" then argv.drop 1 else argv
  let cmd :: params := argv | do
    reportError prog "expected a command"
    return exitUsage
  if cmd.startsWith "-" || (timeFormat fmt argv 0 0 0 0).isNone then
    reportError prog "unsupported option or format"
    return exitUsage
  let start ← IO.monoMsNow
  let result ← (IO.Process.spawn { cmd, args := params.toArray }).toBaseIO
  let .ok child := result | do
    if let .error e := result then
      reportFileError prog cmd e
      if let .noFileOrDirectory .. := e then return 127
    return 126
  let code ← child.wait
  let elapsed := (← IO.monoMsNow) - start
  -- A standalone time process waits for exactly one child.
  let (user, system) ← childCpuMs
  if code != 0 then IO.eprintln s!"Command exited with non-zero status {code}"
  let some line := timeFormat fmt argv code elapsed user.toNat system.toNat | return exitUsage
  IO.eprintln line
  return code

abbrev TimeApplet := AppletTag "time" runTime

end Lutils
