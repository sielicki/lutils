-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common
import Lutils.Shared.Duration
import Lutils.Shared.ExecStatus

namespace Lutils

private def pollIntervalMs : Nat := 10
private def timedOutStatus : UInt32 := 124

private def waitUntilTimeout {cfg : IO.Process.StdioConfig} (child : IO.Process.Child cfg)
    (ms : Nat) : IO (Option UInt32) := do
  if ms == 0 then return some (← child.wait)
  let deadline := (← IO.monoMsNow) + ms
  repeat
    if let some code ← child.tryWait then return some code
    let now ← IO.monoMsNow
    if now >= deadline then break
    IO.sleep (min pollIntervalMs (deadline - now)).toUInt32
  return none

namespace Timeout

inductive Request where
  | help
  | version
  | run (preserveStatus : Bool) (killAfter ms : Nat) (cmd : String) (argv : List String)

def parse (args : List String) : Except String Request := go false 0 args
where
  go (preserve : Bool) (killAfter : Nat) : List String → Except String Request
    | [] => .error "expected duration and command"
    | "--preserve-status" :: rest => go true killAfter rest
    | "-k" :: rest | "--kill-after" :: rest => do
      let delay :: more := rest | throw "missing kill-after duration"
      go preserve (← Duration.parse delay).timeoutMs more
    | ["--help"] => .ok .help
    | ["--version"] => .ok .version
    | opt :: rest => do
      if opt.startsWith "--kill-after=" then
        let delay ← Duration.parse (opt.drop "--kill-after=".length).copy
        go preserve delay.timeoutMs rest
      else if opt.startsWith "-k" then
        let delay ← Duration.parse (opt.drop 2).copy
        go preserve delay.timeoutMs rest
      else
        let (duration, cmd, argv) ← match opt :: rest with
          | "--" :: d :: cmd :: argv | d :: cmd :: argv => pure (d, cmd, argv)
          | _ => throw "expected duration and command"
        return .run preserve killAfter (← Duration.parse duration).timeoutMs cmd argv

#guard match parse ["--preserve-status", "-k.0001", "--", "0", "cmd", "-k"] with
  | .ok (.run true 1 0 "cmd" ["-k"]) => true
  | _ => false
#guard match parse ["--kill-after=1m", "0.0001s", "cmd"] with
  | .ok (.run false 60000 1 "cmd" []) => true
  | _ => false
#guard (parse ["-k"]).toOption.isNone

end Timeout

/-- Send TERM at the deadline, then KILL if the child outlasts the grace period. -/
def runTimeout : Applet := fun prog args => do
  match Timeout.parse args with
  | .error message =>
      reportError prog message
      return ExecStatus.wrapperFailed
  | .ok .help => helpAndExit prog "timeout [--preserve-status] [-k DURATION|--kill-after=DURATION] DURATION COMMAND [ARG]..."
  | .ok .version => versionAndExit prog
  | .ok (.run preserveStatus killAfter ms cmd argv) =>
      try
        let child ← IO.Process.spawn { cmd, args := argv.toArray, setsid := true }
        if let some code ← waitUntilTimeout child ms then return code
        child.kill false
        if let some code ← waitUntilTimeout child killAfter then
          return if preserveStatus then code else timedOutStatus
        child.kill true
        return ← child.wait
      catch e =>
        reportFileError prog cmd e
        if let .noFileOrDirectory .. := e then return ExecStatus.notFound
        return ExecStatus.wrapperFailed

/-- Standalone entry point for `timeout`. -/
abbrev TimeoutApplet := AppletTag "timeout" runTimeout

end Lutils
