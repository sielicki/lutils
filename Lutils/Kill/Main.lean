-- SPDX-License-Identifier: Apache-2.0
/-
Usage: kill [-s SIGNAL | --signal SIGNAL | -SIGNAL] PID...
       kill -l|--list [NAME|NUMBER|STATUS]
List standard Linux signals or translate a name, number or shell exit status.
-/
import Lutils.Shared.Posix

namespace Lutils

open Posix

-- Standard signals in Linux x86-64 and arm64 number order, starting at 1.
private def killSignalNames : List String :=
  ["HUP", "INT", "QUIT", "ILL", "TRAP", "ABRT", "BUS", "FPE", "KILL", "USR1",
   "SEGV", "USR2", "PIPE", "ALRM", "TERM", "STKFLT", "CHLD", "CONT", "STOP",
   "TSTP", "TTIN", "TTOU", "URG", "XCPU", "XFSZ", "VTALRM", "PROF", "WINCH",
   "IO", "PWR", "SYS"]

-- Keep aliases alongside their canonical names without shifting signal numbers.
private def killSignalTable : List (String × Nat) :=
  killSignalNames.zipIdx.flatMap fun (name, i) =>
    let aliases := match name with
      | "ABRT" => ["IOT"]
      | "CHLD" => ["CLD"]
      | "IO" => ["POLL"]
      | _ => []
    (name :: aliases).map fun key => (key, i + 1)

private def killSignalNumber (raw : String) : Option Nat :=
  -- SIG is a prefix for names only. In particular SIG9 must never send KILL.
  if let some n := raw.toNat? then
    if n <= 64 then some n else none
  else
    let name := raw.toUpper
    let key := if name.startsWith "SIG" then (name.drop 3).toString else name
    (killSignalTable.find? (fun entry => entry.1 == key)).map Prod.snd

private def killSignalHelp : String :=
  let rows := killSignalTable ++ [("RTMIN", 34), ("RTMAX", 64)]
  "\n".intercalate (rows.map fun (name, n) =>
    padLeft 2 ' ' (toString n) ++ " " ++ name ++ String.ofList (List.replicate (8 - name.length) ' '))

private def listKillSignal (raw : String) : IO Unit := do
  if let some n := raw.toNat? then
    let sig := if n >= 128 then n - 128 else n
    if sig == 0 then invalid "unknown signal"
    let some name := killSignalNames[sig - 1]? | invalid "unknown signal"
    IO.println name
  else
    let some n := killSignalNumber raw | invalid "unknown signal"
    IO.println n

private def sendKillSignal (args : List String) : IO Unit := do
  let (raw, ids, explicitSignal) ← match args with
    | [] | ["-s"] | ["--signal"] => invalid "not enough arguments"
    | "-s" :: raw :: ids | "--signal" :: raw :: ids => pure (raw, ids, true)
    | flag :: ids =>
      if flag.startsWith "-" then pure ((flag.drop 1).toString, ids, false)
      else pure ("TERM", args, false)
  let some sig := killSignalNumber raw
    | if explicitSignal then invalid s!"unknown signal {raw}; valid signals:\n{killSignalHelp}"
      else invalid s!"invalid signal name or number: {raw}"
  if ids.isEmpty then invalid "not enough arguments"
  -- Validate every target before the first call to kill(2).
  let pids ← ids.mapM processId
  for pid in pids do sendSignal pid sig.toUInt32

def runKill : Applet :=
  command "kill [-s SIGNAL | --signal SIGNAL | -SIGNAL] PID...\n       kill -l|--list [NAME|NUMBER|STATUS]" fun args => do
    match args with
    | "-l" :: rest | "--list" :: rest =>
      match rest with
      | [] => IO.println (" ".intercalate killSignalNames)
      | [arg] => listKillSignal arg
      | _ => invalid "expected at most one signal"
    | _ => sendKillSignal args

/-- Standalone entry point for `kill`. -/
abbrev KillApplet := AppletTag "kill" runKill

end Lutils
