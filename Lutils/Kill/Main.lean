/-
Usage: kill [-s SIGNAL | -SIGNAL] PID...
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

private def listKillSignal (raw : String) : IO Unit := do
  if let some n := raw.toNat? then
    let sig := if n >= 128 then n - 128 else n
    if sig == 0 then invalid "unknown signal"
    let some name := killSignalNames[sig - 1]? | invalid "unknown signal"
    IO.println name
  else
    let name := raw.toUpper
    let key := if name.startsWith "SIG" then (name.drop 3).toString else name
    let some index := killSignalNames.idxOf? key | invalid "unknown signal"
    IO.println (index + 1)

def runKill : Applet :=
  command "kill [-s SIGNAL | -SIGNAL] PID...\n       kill -l|--list [NAME|NUMBER|STATUS]" fun args => do
    match args with
    | "-l" :: rest | "--list" :: rest =>
      match rest with
      | [] => IO.println (" ".intercalate killSignalNames)
      | [arg] => listKillSignal arg
      | _ => invalid "expected at most one signal"
    | _ => signalArgs args

/-- Multicall registration for `kill`. -/
abbrev KillApplet := AppletTag "kill" runKill

end Lutils
