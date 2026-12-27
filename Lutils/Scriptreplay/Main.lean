-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
import Lutils.Shared.TextApplet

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
private def replayDecimal (s : String) : Except String (Nat × Nat) := do
  let (whole, fraction) ← match s.splitOn "." with
    | [n] => pure (n, "")
    | [n, f] => pure (n, f)
    | _ => throw "invalid decimal"
  let some n := (whole ++ fraction).toNat? | throw "invalid decimal"
  return (n, 10 ^ fraction.length)

private def replayPlan (timing divisor : String) (available : Nat) :
    Except String (ReplayPlan available) := do
  let (speed, scale) ← replayDecimal divisor
  if speed == 0 then throw "divisor must be positive"
  let mut plan : ReplayPlan available := ⟨#[], available, by simp⟩
  for line in timing.splitOn "\n" do
    let fields := wordsOf line
    if fields.isEmpty then continue
    let [delay, count] := fields | throw "invalid timing record"
    let (n, d) ← replayDecimal delay
    let divisorMs := d * speed
    let ms := (n * scale * 1000 + divisorMs / 2) / divisorMs
    if ms >= UInt32.size then throw "delay is too large"
    let event := ReplayEvent.mk ms.toUInt32 (← TextApplet.parseNatural count)
    if fits : event.size ≤ plan.remaining then
      plan := ⟨plan.events.push event, plan.remaining - event.size, (plan.push_iff event).mpr fits⟩
    else throw "short typescript"
  return plan

#guard match replayPlan "0.00075 2\n\n0.003 3\n" "1.5" 6 with
  | .ok plan => plan.remaining == 1 && plan.events.map (fun e => (e.delayMs, e.size)) == #[(1, 2), (2, 3)]
  | _ => false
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
      let chunk ← script.read (min remaining 65536).toUSize
      if chunk.isEmpty then throw (IO.userError "short typescript")
      stdout.write chunk
      remaining := remaining - chunk.size
    stdout.flush
  return exitOk

/-- Standalone entry point for `scriptreplay`. -/
abbrev ScriptreplayApplet := AppletTag "scriptreplay" runScriptreplay

end Lutils
