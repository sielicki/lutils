-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common
import Lutils.Shared.ExecStatus
import Lutils.Shared.TimeUnits

namespace Lutils

open Lutils.TimeUnits

@[extern "lu_child_cpu_ms"] private opaque childCpuMs : IO (UInt64 × UInt64)

namespace Time

private def decimalPlaces : Nat := 2
def centisecondsPerSecond : Nat := 10 ^ decimalPlaces
private def millisPerCentisecond := millisPerSecond / centisecondsPerSecond

/-- Discard incomplete hundredths before splitting the decimal display.
In particular, 999 ms still prints as 0.99 seconds. -/
def secondParts (ms : Nat) : Nat × Fin centisecondsPerSecond :=
  let ticks := ms / millisPerCentisecond
  (ticks / centisecondsPerSecond, ⟨ticks % centisecondsPerSecond, Nat.mod_lt _ (by decide)⟩)

theorem secondParts_exact (ms : Nat) :
    let (seconds, fraction) := secondParts ms
    100 * seconds + fraction.val = ms / 10 :=
  Nat.div_add_mod (ms / 10) 100

private def hundredths (ms : Nat) : String :=
  let (seconds, fraction) := secondParts ms
  s!"{seconds}.{padLeft decimalPlaces '0' (toString fraction.val)}"

def millisPerMinute := secondsPerMinute * millisPerSecond

/-- Elapsed hours can exceed 23. Keep the last minute in milliseconds
until the display format determines whether to show fractional seconds. -/
def clockParts (ms : Nat) : Nat × Fin minutesPerHour × Fin millisPerMinute :=
  let minutes := ms / millisPerMinute
  (minutes / minutesPerHour, ⟨minutes % minutesPerHour, Nat.mod_lt _ (by decide)⟩,
    ⟨ms % millisPerMinute, Nat.mod_lt _ (by decide)⟩)

theorem clockParts_exact (ms : Nat) :
    let (hours, minutes, rest) := clockParts ms
    60000 * (60 * hours + minutes.val) + rest.val = ms := by
  change 60000 * (60 * (ms / 60000 / 60) + ms / 60000 % 60) + ms % 60000 = ms
  rw [Nat.div_add_mod, Nat.div_add_mod]

private def clockTime (ms : Nat) : String :=
  let (hours, minutes, rest) := clockParts ms
  if hours == 0 then
    s!"{minutes.val}m {hundredths rest.val}s"
  else
    let secs := padLeft 2 '0' (toString (rest.val / millisPerSecond))
    s!"{hours}h {minutes.val}m {secs}s"

#guard [0, 9, 10, 999, 1000].map hundredths == ["0.00", "0.00", "0.01", "0.99", "1.00"]
#guard clockTime 3599999 == "59m 59.99s"
#guard clockTime 3600000 == "1h 0m 00s"
#guard clockTime 90061000 == "25h 1m 01s"

def format (fmt : String) (argv : List String) (code : UInt32)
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

#guard format "%e %U %S" [] 0 1009 1010 1999 == some "1.00 1.01 1.99"

end Time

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
  if cmd.startsWith "-" || (Time.format fmt argv 0 0 0 0).isNone then
    reportError prog "unsupported option or format"
    return exitUsage
  let start ← IO.monoMsNow
  match ← (IO.Process.spawn { cmd, args := params.toArray }).toBaseIO with
  | .error e =>
    reportFileError prog cmd e
    return ExecStatus.ofError e
  | .ok child =>
    let code ← child.wait
    let elapsed := (← IO.monoMsNow) - start
    -- A standalone time process waits for exactly one child.
    let (user, system) ← childCpuMs
    if code != 0 then IO.eprintln s!"Command exited with non-zero status {code}"
    let some line := Time.format fmt argv code elapsed user.toNat system.toNat | return exitUsage
    IO.eprintln line
    return code

abbrev TimeApplet := AppletTag "time" runTime

end Lutils
