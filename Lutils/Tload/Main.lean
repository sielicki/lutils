-- SPDX-License-Identifier: Apache-2.0
/-
`tload` prints one load snapshot by default. An explicit delay repeats it.
The scale gives bar characters per load unit. Zero selects the default of one.
-/
import Lutils.Shared.Linux
import Lutils.Shared.LinuxLoad
import Lutils.Shared.TextApplet
import Lutils.Seq.Main

namespace Lutils

open Linux

-- procps parses a signed decimal long before checking the unsigned alarm interval.
private def parseDelay (raw : String) : IO Nat := do
  let failure := s!"failed to parse argument: '{raw}'"
  let (negative, digits) := match raw.toList.dropWhile isAsciiSpace with
    | '-' :: rest => (true, rest)
    | '+' :: rest => (false, rest)
    | rest => (false, rest)
  if digits.isEmpty then throw (IO.userError failure)
  let limit := if negative then 9223372036854775808 else 9223372036854775807
  let mut seconds := 0
  for c in digits do
    unless c.isDigit do throw (IO.userError failure)
    seconds := seconds * 10 + (c.toNat - '0'.toNat)
    if seconds > limit then throw (IO.userError (failure ++ ": Numerical result out of range"))
  if negative || seconds == 0 then throw (IO.userError "delay must be positive integer")
  if seconds > 4294967295 then throw (IO.userError "too large delay value")
  return seconds

private def printSnapshot (scale : Decimal) : IO Unit := do
  for (minutes, avg) in [1, 5, 15].zip (← loads) do
    let some load := parseDecimal avg | throw (IO.userError s!"invalid load: {avg}")
    -- Multiply before truncating so fractional load contributes to the bar.
    let width := load.value.toNat * scale.value.toNat / 10 ^ (load.scale + scale.scale)
    let bar := String.ofList (List.replicate (min width 70) '#')
    IO.println s!"{minutes}m {avg} {bar}"

def runTload : Applet := linuxApplet
    "tload [-s NUMBER | --scale NUMBER] [-d SECONDS | --delay SECONDS]" fun args => do
  let opts ← TextApplet.parse args [] ["-s", "--scale", "-d", "--delay"]
  let defaultScale : Decimal := { value := 1, scale := 0 }
  let mut scale := defaultScale
  let mut delay := 0
  for (key, raw) in opts.options.reverse do
    if key == "-d" || key == "--delay" then
      delay ← parseDelay raw
    else
      let some d := parseDecimal raw | usageError
      if d.value < 0 then usageError
      scale := if d.value == 0 then defaultScale else d
  unless opts.operands.isEmpty do usageError
  repeat
    printSnapshot scale
    if delay == 0 then return exitOk
    (← IO.getStdout).flush
    -- Avoid overflowing IO.sleep's UInt32 millisecond argument.
    for _ in [:delay] do IO.sleep 1000

abbrev TloadApplet := AppletTag "tload" runTload

end Lutils
