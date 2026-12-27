-- SPDX-License-Identifier: Apache-2.0
import Lutils.Sleep.Main

namespace Lutils

-- Only a literal zero duration disables a timer. Keep positive intervals
-- below the sleep parser's millisecond resolution bounded.
private def parseTimeoutMs (prog s : String) : IO (Except UInt32 Nat) := do
  let .ok ms ← parseSleepDuration prog s | return .error 125
  if ms == 0 && s.toList.any (fun c => c.isDigit && c != '0') then
    return .ok 1
  return .ok ms

private def waitUntilTimeout {cfg : IO.Process.StdioConfig} (child : IO.Process.Child cfg)
    (ms : Nat) : IO (Option UInt32) := do
  if ms == 0 then return some (← child.wait)
  let deadline := (← IO.monoMsNow) + ms
  repeat
    if let some code ← child.tryWait then return some code
    let now ← IO.monoMsNow
    if now >= deadline then break
    IO.sleep (min 10 (deadline - now)).toUInt32
  return none

/-- Send TERM at the deadline, then KILL if the child outlasts the grace period. -/
def runTimeout : Applet := fun prog args => do
  let mut rest := args
  let mut preserveStatus := false
  let mut killAfter := 0
  repeat
    match rest with
    | "--preserve-status" :: tail => preserveStatus := true; rest := tail
    | "-k" :: tail | "--kill-after" :: tail =>
        let delay :: more := tail | do
          reportError prog "missing kill-after duration"
          return 125
        let .ok ms ← parseTimeoutMs prog delay | return 125
        killAfter := ms
        rest := more
    | opt :: tail =>
        if opt.startsWith "--kill-after=" then
          rest := "-k" :: (opt.drop "--kill-after=".length).toString :: tail
        else if opt.startsWith "-k" then
          rest := "-k" :: (opt.drop 2).toString :: tail
        else break
    | [] => break
  match rest with
  | ["--help"] => helpAndExit prog "timeout [--preserve-status] [-k DURATION|--kill-after=DURATION] DURATION COMMAND [ARG]..."
  | ["--version"] => versionAndExit prog
  | "--" :: duration :: cmd :: argv | duration :: cmd :: argv =>
      let .ok ms ← parseTimeoutMs prog duration | return 125
      try
        let child ← IO.Process.spawn { cmd, args := argv.toArray, setsid := true }
        if let some code ← waitUntilTimeout child ms then return code
        child.kill false
        if let some code ← waitUntilTimeout child killAfter then
          return if preserveStatus then code else 124
        child.kill true
        return ← child.wait
      catch e =>
        reportFileError prog cmd e
        if let .noFileOrDirectory .. := e then return 127
        return 125
  | _ =>
      reportError prog "expected duration and command"
      return 125

/-- Standalone entry point for `timeout`. -/
abbrev TimeoutApplet := AppletTag "timeout" runTimeout

end Lutils
