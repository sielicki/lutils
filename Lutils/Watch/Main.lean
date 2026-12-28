-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.RoundNearest
import Lutils.Shared.TimeUnits

namespace Lutils

open Linux

namespace Watch

-- Procps clamps delays to a tenth of a second through 31 days.
def maxSeconds : Nat := TimeUnits.secondsPerDay * 31
def minMillis : Nat := 100
def maxMillis : Nat := maxSeconds * TimeUnits.millisPerSecond

abbrev Interval := { ms : Nat // minMillis ≤ ms ∧ ms ≤ maxMillis }

private def defaultInterval : Interval := ⟨2 * TimeUnits.millisPerSecond, by decide⟩

private def clampMillis (ms : Nat) : Interval :=
  ⟨max minMillis (min maxMillis ms), by
    have : minMillis ≤ maxMillis := by decide
    omega⟩

/-- The delay passed to `IO.sleep` is exactly the delay shown in the title. -/
theorem sleep_exact (interval : Interval) : interval.val.toUInt32.toNat = interval.val := by
  have fits : interval.val < 2 ^ 32 := Nat.lt_of_le_of_lt interval.property.2 (by decide)
  exact Nat.mod_eq_of_lt fits

def appendDigit (n : Nat) (c : Char) : Nat := n * 10 + (c.toNat - '0'.toNat)

private def boundedDigit (n : Nat) (c : Char) : Nat := min maxSeconds (appendDigit n c)

-- The fourth decimal digit of seconds decides half-millisecond ties.
private def fractionDigits : Nat := 4
private def tenthsPerMillisecond : Nat := 10

#guard 10 ^ fractionDigits == TimeUnits.millisPerSecond * tenthsPerMillisecond

private def fractionalTenths (fraction : List Char) : Nat :=
  let digits := fraction.take fractionDigits
  let padded := digits ++ List.replicate (fractionDigits - digits.length) '0'
  (String.ofList padded).toNat?.getD 0

/-- Cap every prefix so even very long decimal inputs use bounded arithmetic. -/
def milliseconds (whole : List Char) (tenthsMs : Nat) : Interval :=
  let seconds := whole.foldl boundedDigit 0
  let fraction := roundNearest tenthsMs tenthsPerMillisecond
  clampMillis (seconds * TimeUnits.millisPerSecond + fraction)

/-- Whole seconds contribute an integral number of milliseconds, so rounding
the fraction separately cannot lose a carry into the seconds field. -/
private theorem round_seconds (s tenths : Nat) :
    (s * 10000 + tenths + 5) / 10 = s * 1000 + (tenths + 5) / 10 := by
  have scale : s * 10000 = 10 * (s * 1000) := by
    rw [Nat.mul_comm 10, Nat.mul_assoc, show 1000 * 10 = 10000 by rfl]
  rw [Nat.add_assoc, scale, Nat.mul_add_div (m := 10) (by decide)]

private theorem cap_seconds (limit s frac : Nat) :
    min (limit * 1000) (min limit s * 1000 + frac) =
      min (limit * 1000) (s * 1000 + frac) := by
  omega

private theorem bounded_seconds (whole : List Char) :
    whole.foldl boundedDigit 0 = min maxSeconds (whole.foldl appendDigit 0) := by
  have aux (digits : List Char) (n : Nat) :
      digits.foldl boundedDigit (min maxSeconds n) = min maxSeconds (digits.foldl appendDigit n) := by
    induction digits generalizing n with
    | nil => rfl
    | cons c cs ih =>
      have step : boundedDigit (min maxSeconds n) c = min maxSeconds (appendDigit n c) := by
        unfold boundedDigit appendDigit
        omega
      rw [List.foldl_cons, step, ih, List.foldl_cons]
  simpa only [Nat.min_eq_right (Nat.zero_le maxSeconds)] using aux whole 0

/-- Capping each prefix gives the same result as reading the full decimal number
of tenths of a millisecond, rounding once, then applying the two limits. -/
theorem milliseconds_spec (whole : List Char) (tenthsMs : Nat) :
    (milliseconds whole tenthsMs).val = max 100 (min (maxSeconds * 1000)
      ((whole.foldl appendDigit 0 * 10000 + tenthsMs + 5) / 10)) := by
  change max 100 (min (maxSeconds * 1000)
    (whole.foldl boundedDigit 0 * 1000 + (tenthsMs + 5) / 10)) = _
  rw [bounded_seconds, cap_seconds, round_seconds]

/-- Procps intervals are decimal seconds with either radix character. Validate the
entire argument before rounding to milliseconds or allowing a command to run. -/
def parseInterval (s : String) (reason : String := "failed to parse argument") :
    Except String Interval := do
  let (negative, digits) := match s.toList.dropWhile isAsciiSpace with
    | '-' :: rest => (true, rest)
    | '+' :: rest => (false, rest)
    | rest => (false, rest)
  let (whole, rest) := digits.span Char.isDigit
  let fraction : List Char ← match rest with
    | [] => pure []
    | '.' :: tail | ',' :: tail => pure tail
    | _ => throw s!"{reason}: '{s}': Invalid argument"
  if (whole.isEmpty && fraction.isEmpty) || !fraction.all Char.isDigit then
    throw s!"{reason}: '{s}'"
  if negative then return clampMillis 0
  return milliseconds whole (fractionalTenths fraction)

structure Options where
  interval : Interval
  limit : Option Nat := none
  title : Bool := true
  exitOnError : Bool := false

private def invalid := "invalid arguments (see --help)"

/-- Validate the environment first, then consume options only up to the child command. -/
def parse (args : List String) (env : Option String := none) :
    Except String (Options × String × List String) := do
  let interval : Interval ← match env with
    | none => pure defaultInterval
    | some delay => parseInterval delay "Could not parse interval from WATCH_INTERVAL"
  go { interval } args
where
  go (opts : Options) : List String → Except String (Options × String × List String)
    | [] | ["--"] => .error invalid
    | "--" :: cmd :: params => .ok (opts, cmd, params)
    | "-e" :: tail | "--errexit" :: tail => go { opts with exitOnError := true } tail
    | "-x" :: tail | "--exec" :: tail => go opts tail
    | "-t" :: tail | "--no-title" :: tail => go { opts with title := false } tail
    | "-n" :: delay :: tail | "--interval" :: delay :: tail => do
      go { opts with interval := ← parseInterval delay } tail
    | "--count" :: n :: tail => do
      let count ← parseNumber n
      if count == 0 then throw invalid
      go { opts with limit := some count } tail
    | arg :: tail => do
      if arg.startsWith "--interval=" then
        let interval ← parseInterval (arg.drop "--interval=".length).copy
        go { opts with interval } tail
      else if arg.startsWith "-n" && arg != "-n" then
        let interval ← parseInterval (arg.drop 2).copy
        go { opts with interval } tail
      else if arg.startsWith "-" then throw invalid
      else return (opts, arg, tail)

#guard ((parseInterval " +.12549").toOption.map Subtype.val) == some 125
#guard ((parseInterval "0.9995").toOption.map Subtype.val) == some 1000
#guard ((parseInterval "2678400.0005").toOption.map Subtype.val) == some 2678400000
#guard ((parse ["cmd"]).toOption.map (fun p => p.1.interval.val)) == some 2000
#guard ((parseInterval "-1").toOption.map Subtype.val) == some 100
#guard ((parseInterval "99999999999999999999").toOption.map Subtype.val) == some 2678400000
#guard (parseInterval "-.1255x").toOption.isNone
#guard match parse ["--", "-e", "-t"] (some "1,5") with
  | .ok (opts, "-e", ["-t"]) => opts.interval.val == 1500 && opts.title && !opts.exitOnError
  | _ => false
#guard match parse ["--interval=1,5", "-n.1255", "cmd", "-e", "--count", "0"] (some "2") with
  | .ok (opts, "cmd", ["-e", "--count", "0"]) => opts.interval.val == 126 && !opts.exitOnError
  | _ => false
#guard match parse ["-n1", "cmd"] (some "bad") with
  | .error msg => msg == "Could not parse interval from WATCH_INTERVAL: 'bad': Invalid argument"
  | _ => false
#guard (parse ["--count", "0", "cmd"]).toOption.isNone

end Watch

/-- `watch [-e|--errexit] [-x] [-t] [-n SECONDS] [--count N] COMMAND [ARG...]` repeats a
command directly. With `-e`, return the first nonzero child status without prompting. -/
def runWatch : Applet := linuxApplet "watch [-e|--errexit] [-x] [-t] [-n SECONDS] [--count N] COMMAND [ARG...]" fun args => do
  let (opts, cmd, params) ← IO.ofExcept (Watch.parse args (← IO.getEnv "WATCH_INTERVAL"))
  let mut count := 0
  repeat
    if opts.title then putStr s!"Every {opts.interval.val}ms: {cmd}\n"
    let child ← IO.Process.spawn { cmd := cmd, args := params.toArray }
    let code ← child.wait
    if opts.exitOnError && code != exitOk then return code
    count := count + 1
    if opts.limit == some count then return code
    IO.sleep opts.interval.val.toUInt32

abbrev WatchApplet := AppletTag "watch" runWatch

end Lutils
