import Lutils.Shared.Linux
import Lutils.Shared.LinuxProcess

namespace Lutils

open Linux

/-- top [-b] [-n 1] [-o RES] [-p PID[,PID...]]...
Print one RSS-sorted snapshot. Repeated PID lists combine, and PID 0 selects top itself. -/
def runTop : Applet := linuxApplet "top [-b] [-n 1] [-o RES] [-p PID[,PID...]]..." fun args => do
  let self := (← IO.Process.getPID).toNat
  let mut rest := args
  let mut ids : List Nat := []
  repeat
    match rest with
    | [] => break
    | "-b" :: tail | "-n" :: "1" :: tail | "-o" :: "RES" :: tail => rest := tail
    | "-p" :: value :: tail | "--pid" :: value :: tail =>
        for item in value.splitOn "," do
          let pid ← number item
          let pid := if pid == 0 then self else pid
          ids := pid :: ids
        rest := tail
    | _ => usageError
  let tasks ← processes
  let tasks := if ids.isEmpty then tasks else tasks.filter (fun row => ids.contains row.pid)
  IO.println s!"Tasks: {tasks.length}    Load: {← textAt "/proc/loadavg"}"
  IO.println processHeader
  for row in tasks.mergeSort (fun a b => a.rss >= b.rss) do IO.println (processColumns row)
  return exitOk

abbrev TopApplet := AppletTag "top" runTop

end Lutils
