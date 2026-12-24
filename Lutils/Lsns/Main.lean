import Lutils.Shared.Linux

namespace Lutils

open Linux

def runLsns : Applet := linuxApplet "lsns [-p PID]" fun args => do
  let pid ← match args with
    | [] => pure (← IO.Process.getPID).toNat
    | ["-p", arg] | ["--task", arg] => number arg
    | _ => usageError
  let names ← entries s!"/proc/{pid}/ns"
  IO.println "TYPE PID"
  for name in names do IO.println s!"{name} {pid}"
  return exitOk

abbrev LsnsApplet := AppletTag "lsns" runLsns

end Lutils
