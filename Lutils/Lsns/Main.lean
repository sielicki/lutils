import Lutils.Shared.Linux

namespace Lutils

open Linux

/-- List namespaces for one task (default: self). Repeat -t or --type to select multiple types. -/
def runLsns : Applet := linuxApplet "lsns [-p PID] [-t TYPE | --type TYPE]..." fun args => do
  let mut task : Option Nat := none
  let mut types : List String := []
  let mut rest := args
  repeat
    match rest with
    | [] => break
    | "-p" :: arg :: tail | "--task" :: arg :: tail =>
        if task.isSome then usageError
        task := some (← number arg)
        rest := tail
    | "-t" :: name :: tail | "--type" :: name :: tail =>
        types := name :: types
        rest := tail
    | arg :: tail =>
        if arg.startsWith "--type=" then types := (arg.drop 7).copy :: types
        else if arg.startsWith "-t" && arg != "-t" then types := (arg.drop 2).copy :: types
        else usageError
        rest := tail
  for name in types do
    unless ["mnt", "net", "ipc", "user", "pid", "uts", "cgroup", "time"].contains name do
      throw (IO.userError s!"unknown namespace type: {name}")
  let pid := task.getD (← IO.Process.getPID).toNat
  let names ← entries s!"/proc/{pid}/ns"
  IO.println "TYPE PID"
  for name in names do
    if types.isEmpty || types.contains name then IO.println s!"{name} {pid}"
  return exitOk

abbrev LsnsApplet := AppletTag "lsns" runLsns

end Lutils
