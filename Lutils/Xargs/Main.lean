-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.ExecStatus
import Lutils.Xargs.Batch

namespace Lutils

-- A child returning 255 asks xargs to stop launching new batches.
private def stopRequest : UInt32 := 255
private def batchFailed : UInt32 := 123
private def halted : UInt32 := 124

private def childStatus (status code : UInt32) : UInt32 :=
  if code == stopRequest then halted
  else if code == exitOk then status
  else max status batchFailed

/-- Draining outstanding workers cannot undo an earlier stop request. -/
private theorem childStatus_halted (code : UInt32) : childStatus halted code = halted := by
  unfold childStatus
  split
  · rfl
  split
  · rfl
  · decide

#guard childStatus 0 1 == 123 && childStatus 0 255 == 124
#guard childStatus 123 0 == 123 && childStatus 123 255 == 124

private def drain {cfg : IO.Process.StdioConfig} (active : List (IO.Process.Child cfg))
    (status : UInt32) : IO UInt32 := do
  let mut result := status
  for child in active do result := childStatus result (← child.wait)
  return result

private def workerPollMs : UInt32 := 2

/-- Wait for any available slot. Waiting on the oldest child alone can
deadlock a batch whose worker is waiting for the next item to start. -/
private def awaitSlot {cfg : IO.Process.StdioConfig} (active : List (IO.Process.Child cfg))
    (jobs : Nat) (status : UInt32) : IO (List (IO.Process.Child cfg) × UInt32) := do
  if jobs == 1 then return ([], ← drain active status)
  let mut result := status
  let mut live := active
  repeat
    let mut pending := []
    for child in live do
      if let some code ← child.tryWait then
        result := childStatus result code
      else pending := child :: pending
    live := pending
    if jobs == 0 || live.length < jobs || result == halted then break
    IO.sleep workerPollMs
  return (live, result)

private def runBatches (opts : Xargs.Options) (cmd : String) (fixed : List String)
    (groups : List (List String)) : IO UInt32 := do
  let command := if cmd.isEmpty then "echo" else cmd
  let unicode ← if opts.verbose then unicodeLocale else pure false
  let stdin : IO.Process.Stdio := if opts.argFile == "-" then .null else .inherit
  let mut remaining := groups
  let mut status := exitOk
  let mut active : List (IO.Process.Child { stdin }) := []
  repeat
    let (ready, code) ← awaitSlot active opts.jobs status
    active := ready
    status := code
    if status == halted then break
    let launch : IO (List (List String) × List (IO.Process.Child { stdin })) := do
      let (argv, rest) ← IO.ofExcept (Xargs.nextCommand opts command fixed remaining)
      if opts.verbose then IO.eprintln (Xargs.traceCommand unicode command argv)
      if cmd.isEmpty then
        IO.println (" ".intercalate argv)
        return (rest, active)
      let child ← IO.Process.spawn { cmd, args := argv.toArray, stdin }
      return (rest, child :: active)
    match ← launch.toBaseIO with
    | .ok (rest, workers) =>
      active := workers
      remaining := rest
    | .error err =>
      discard (drain active status)
      throw err
    if remaining.isEmpty then break
  drain active status

private def xargsUsage : String :=
  "xargs [-0|--null|-d DELIM|--delimiter=DELIM] [-a FILE|--arg-file=FILE] " ++
  "[-E STR|--eof=STR] [-r|--no-run-if-empty] [-t|--verbose] [-x|--exit] " ++
  "[-P N|--max-procs=N] [-s N|--max-chars=N] " ++
  "[-n N|--max-args=N|-L N|--max-lines=N|-I STR|--replace=STR] [--] [COMMAND ...]"

def runXargs : Applet := fun prog args => do
  match Xargs.parse args with
  | .ok .help => helpAndExit prog xargsUsage
  | .ok .version => versionAndExit prog
  | .error message =>
    reportError prog message
    return exitFail
  | .ok (.run opts cmd fixed) =>
    for warning in opts.warnings.reverse do reportError prog warning
    if opts.eof.isSome && opts.delimiter.isSome then
      reportError prog "warning: the -E option has no effect if -0 or -d is used.\n"
    let input ← try readOperandBytes opts.argFile catch e =>
      reportFileError prog opts.argFile e
      return exitFail
    try
      let groups ← IO.ofExcept (Xargs.inputGroups input opts)
      if groups.isEmpty && (opts.skipEmpty || opts.group.marker.isSome) then return exitOk
      runBatches opts cmd fixed groups
    catch e =>
      reportError prog (describeError e)
      if let .noFileOrDirectory .. := e then return ExecStatus.notFound
      if let .permissionDenied .. := e then return ExecStatus.cannotInvoke
      return exitFail

/-- Standalone entry point for `xargs`. -/
abbrev XargsApplet := AppletTag "xargs" runXargs

end Lutils
