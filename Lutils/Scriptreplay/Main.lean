-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
import Lutils.Shared.RoundNearest
import Lutils.Shared.TextApplet
import Lutils.Shared.TimeUnits

namespace Lutils

private structure ReplayEvent where
  delayMs : UInt32
  size : Nat

private structure ReplayPlan (available : Nat) where
  events : Array ReplayEvent
  remaining : Nat
  accounted : (events.toList.map ReplayEvent.size).sum + remaining = available

/-- Subtracting the next count preserves the byte total exactly when the record fits. -/
private theorem ReplayPlan.push_iff {available : Nat} (plan : ReplayPlan available) (e : ReplayEvent) :
    ((plan.events.push e).toList.map ReplayEvent.size).sum + (plan.remaining - e.size) =
      available ↔ e.size ≤ plan.remaining := by
  simp only [Array.toList_push, List.map_append, List.map_cons, List.map_nil, List.sum_append_nat,
    List.sum_cons, List.sum_nil]
  have := plan.accounted
  omega

/-- Decimal seconds and speed factors use integer ratios until the final
conversion to the millisecond resolution of IO.sleep. -/
private structure ReplayDecimal where
  numerator : Nat
  scale : Nat

private def replayDecimal (s : String) : Except String ReplayDecimal := do
  let (whole, fraction) ← match s.splitOn "." with
    | [n] => pure (n, "")
    | [n, f] => pure (n, f)
    | _ => throw "invalid decimal"
  let some n := (whole ++ fraction).toNat? | throw "invalid decimal"
  return ⟨n, 10 ^ fraction.length⟩

/-- Divide by playback speed before rounding, so fractional milliseconds
can still become whole milliseconds during slow playback. -/
private def scaledMillis (delay speed : ReplayDecimal) : Nat :=
  let numerator := delay.numerator * speed.scale * TimeUnits.millisPerSecond
  let denominator := delay.scale * speed.numerator
  roundNearest numerator denominator

private def replayEvent (speed : ReplayDecimal) (fields : List String) :
    Except String ReplayEvent := do
  let [delay, count] := fields | throw "invalid timing record"
  let ms := scaledMillis (← replayDecimal delay) speed
  if ms ≥ UInt32.size then throw "delay is too large"
  return ⟨ms.toUInt32, ← TextApplet.parseNatural count⟩

private def replayPlan (timing divisor : String) (available : Nat) :
    Except String (ReplayPlan available) := do
  let speed ← replayDecimal divisor
  if speed.numerator == 0 then throw "divisor must be positive"
  let mut plan : ReplayPlan available := ⟨#[], available, by simp⟩
  for line in timing.splitOn "\n" do
    let fields := wordsOf line
    if fields.isEmpty then continue
    let event ← replayEvent speed fields
    if fits : event.size ≤ plan.remaining then
      plan := ⟨plan.events.push event, plan.remaining - event.size, (plan.push_iff event).mpr fits⟩
    else throw "short typescript"
  return plan

#guard match replayPlan "0.00075 2\n\n0.003 3\n" "1.5" 6 with
  | .ok plan => plan.remaining == 1 && plan.events.map (fun e => (e.delayMs, e.size)) == #[(1, 2), (2, 3)]
  | _ => false
#guard match replayPlan "0.00024 1\n0.00025 1\n0.0005 1" "0.5" 3 with
  | .ok plan => plan.events.map ReplayEvent.delayMs == #[0, 1, 1]
  | _ => false
#guard (replayEvent ⟨1, 1⟩ ["4294967.295", "1"]).toOption.map ReplayEvent.delayMs ==
  some 4294967295
#guard (ReplayPlan.remaining <$> replayPlan "0 2\n0 3" "1" 5) = .ok 0
#guard (ReplayPlan.remaining <$> replayPlan "0 2\n0 3\nbad" "1" 4) = .error "short typescript"
#guard (ReplayPlan.remaining <$> replayPlan "bad" "0" 4) = .error "divisor must be positive"
#guard (ReplayPlan.remaining <$> replayPlan "4294967.296 x" "1" 4) = .error "delay is too large"

private def replayArgs (args : List String) : Except String (String × System.FilePath × String) := do
  let timing :: rest := args | throw "missing timing file"
  if rest.length > 2 then throw "too many operands"
  return (timing, rest.headD "typescript", (rest[1]?).getD "1")

def runScriptreplay : Applet := TextApplet.run "scriptreplay TIMING [TYPESCRIPT [DIVISOR]]" fun args => do
  let (timing, file, divisor) ← IO.ofExcept (replayArgs args)
  let size := (← file.metadata).byteSize.toNat
  let plan ← IO.ofExcept (replayPlan (← IO.FS.readFile timing) divisor size)
  let script ← IO.FS.Handle.mk file .read
  let stdout ← IO.getStdout
  for event in plan.events do
    if event.delayMs != 0 then IO.sleep event.delayMs
    let mut remaining := event.size
    while remaining > 0 do
      let chunk ← script.read (min remaining ByteChunkSize.sixtyFourKiB.value.toNat).toUSize
      if chunk.isEmpty then throw (IO.userError "short typescript")
      stdout.write chunk
      remaining := remaining - chunk.size
    stdout.flush
  return exitOk

/-- Standalone entry point for `scriptreplay`. -/
abbrev ScriptreplayApplet := AppletTag "scriptreplay" runScriptreplay

end Lutils
