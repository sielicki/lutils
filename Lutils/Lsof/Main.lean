-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

@[extern "lu_readlink"] private opaque lsofLink (path : @& String) : IO ByteArray

private def processFiles (pid : Nat) : IO Unit := do
  let base := s!"/proc/{pid}"
  let .ok descriptors ← (entries (base ++ "/fd")).toBaseIO | return
  let .ok executable ← (lsofLink (base ++ "/exe")).toBaseIO | return
  let start := ((s!"{pid}\t").toUTF8 ++ executable).push 9
  let output ← IO.getStdout
  for fd in descriptors do
    -- Descriptors can close between readdir and readlink. A target may also
    -- be a pipe, a socket, or a pathname containing arbitrary non-UTF-8 bytes.
    let .ok target ← (lsofLink s!"{base}/fd/{fd}").toBaseIO | continue
    output.write (((start ++ fd.toUTF8).push 9 ++ target).push 10)

def runLsof : Applet := linuxApplet "lsof [-p PID]" fun args => do
  let pids ← match args with
    | [] => do
      let names ← entries "/proc"
      pure (names.filterMap String.toNat?)
    | ["-p", value] => do
      let pid ← number value
      pure [pid]
    | _ => usageError
  let self := (← IO.Process.getPID).toNat
  for pid in pids do
    if pid != self then processFiles pid
  (← IO.getStdout).flush
  return exitOk

abbrev LsofApplet := AppletTag "lsof" runLsof

end Lutils
