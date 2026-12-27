-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

private structure ReplayEvent where
  delayMs : UInt32
  size : Nat

/-- Decimal seconds and speed factors use integer ratios until the final
conversion to the millisecond resolution of IO.sleep. -/
private def replayDecimal (s : String) : IO (Nat × Nat) := do
  let (whole, fraction) ← match s.splitOn "." with
    | [n] => pure (n, "")
    | [n, f] => pure (n, f)
    | _ => throw (IO.userError "invalid decimal")
  let some n := (whole ++ fraction).toNat? | throw (IO.userError "invalid decimal")
  return (n, 10 ^ fraction.length)

private def replayEvents (timing divisor : String) (available : Nat) : IO (Array ReplayEvent) := do
  let (speed, scale) ← replayDecimal divisor
  if speed == 0 then throw (IO.userError "divisor must be positive")
  let mut events := #[]
  let mut remaining := available
  for line in timing.splitOn "\n" do
    let fields := wordsOf line
    if fields.isEmpty then continue
    let [delay, count] := fields | throw (IO.userError "invalid timing record")
    let (n, d) ← replayDecimal delay
    let divisorMs := d * speed
    let ms := (n * scale * 1000 + divisorMs / 2) / divisorMs
    if ms >= UInt32.size then throw (IO.userError "delay is too large")
    let bytes ← TextApplet.natural count
    if bytes > remaining then throw (IO.userError "short typescript")
    remaining := remaining - bytes
    events := events.push (ReplayEvent.mk ms.toUInt32 bytes)
  return events

def runScriptreplay : Applet := TextApplet.run "scriptreplay TIMING [TYPESCRIPT [DIVISOR]]" fun args => do
  let timing :: rest := args | throw (IO.userError "missing timing file")
  if rest.length > 2 then throw (IO.userError "too many operands")
  let file : System.FilePath := rest.headD "typescript"
  let divisor := (rest[1]?).getD "1"
  let size := (← file.metadata).byteSize.toNat
  let events ← replayEvents (← IO.FS.readFile timing) divisor size
  let script ← IO.FS.Handle.mk file .read
  let stdout ← IO.getStdout
  for event in events do
    if event.delayMs != 0 then IO.sleep event.delayMs
    let mut remaining := event.size
    while remaining > 0 do
      let chunk ← script.read (min remaining 65536).toUSize
      if chunk.isEmpty then throw (IO.userError "short typescript")
      stdout.write chunk
      remaining := remaining - chunk.size
    stdout.flush
  return exitOk

/-- Standalone entry point for `scriptreplay`. -/
abbrev ScriptreplayApplet := AppletTag "scriptreplay" runScriptreplay

end Lutils
