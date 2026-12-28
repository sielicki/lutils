-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ascii
import Lutils.Shared.DateFormat
import Lutils.Shared.TimeUnits

namespace Lutils

open Lutils.TimeUnits

namespace Ts

inductive Mode where
  | wall | elapsed | interval
  deriving BEq

def settings (opts : TextApplet.Args) : Except String (Mode × String) := do
  let mode := if ["-i", "-is", "-si"].any opts.has then Mode.interval
    else if opts.has "-s" then Mode.elapsed else Mode.wall
  match opts.operands with
  | [] => return (mode, if mode == .wall then "%b %d %T" else "%T")
  | [fmt] => return (mode, fmt)
  | _ => throw "extra operand"

/-- Given a clock sample, return the next baseline and the microseconds to display. -/
def tick (mode : Mode) (base now : Int) : Int × Int :=
  match mode with
  | .wall => (base, now)
  | .elapsed => (base, now - base)
  | .interval => (now, now - base)

/-- Two consecutive -i timestamps sum to the -s timestamp at the second line,
even if the wall clock moves backwards. -/
theorem interval_sum (start first second : Int) :
    let (next, a) := tick .interval start first
    let (_, b) := tick .interval next second
    a + b = (tick .elapsed start second).2 := by
  simp only [tick]
  omega

#guard (settings {}).toOption == some (.wall, "%b %d %T")
#guard (settings { flags := ["-si"], operands := ["%.S"] }).toOption == some (.interval, "%.S")
#guard (settings { operands := ["x", "y"] }).toOption.isNone
example : tick .interval 1500000 1000000 = (1000000, -500000) := by decide

end Ts

private def microseconds : IO Int := do
  let nanosPerMicro := nanosPerSecond / microsPerSecond
  return (← Std.Time.Timestamp.now).toNanosecondsSinceUnixEpoch.toInt / Int.ofNat nanosPerMicro

private def stampLine (us : Int) (fmt : String) : Except String String := do
  let micros := padLeft 6 '0' (toString (us % Int.ofNat microsPerSecond))
  let frac := fmt.endsWith "%.S" || fmt.endsWith "%.s"
  let fmt := if frac then (fmt.dropEnd 3).copy ++ (if fmt.endsWith "S" then "%S" else "%s") else fmt
  let label ← formatDate (us / Int.ofNat microsPerSecond) (micros ++ "000") fmt
  return if frac then label ++ "." ++ micros else label

#guard (stampLine (-1) "%.S").toOption == some "59.999999"
#guard (stampLine 1000001 "%.S").toOption == some "01.000001"

private def readTsLine (input : IO.FS.Stream) : IO ByteArray := do
  let mut line := ByteArray.empty
  repeat
    -- The underlying buffered fread can wait for the full request. Read one
    -- byte at a time so a live writer need only supply a single line.
    let chunk ← input.read 1
    let some byte := chunk[0]? | break
    line := line.push byte
    if byte == Ascii.Control.lf.byte then break
  return line

/-- Prefix lines with UTC, time since startup, or time since the previous line. -/
def runTs : Applet := TextApplet.run "ts [-is] [FORMAT]" fun args => do
  let (mode, fmt) ← IO.ofExcept do
    Ts.settings (← TextApplet.parseArgs args ["-i", "-s", "-is", "-si"] [])
  let stdin ← IO.getStdin
  let mut base ← microseconds
  repeat
    let line ← readTsLine stdin
    if line.isEmpty then break
    let (next, value) := Ts.tick mode base (← microseconds)
    let label ← IO.ofExcept (stampLine value fmt)
    base := next
    writeStdout ((label ++ " ").toUTF8 ++ line)
  return exitOk

abbrev TsApplet := AppletTag "ts" runTs

end Lutils
