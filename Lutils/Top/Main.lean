-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.LinuxProcess

namespace Lutils

open Linux

private def topOrder (field : String) : IO (ProcessRow → ProcessRow → Bool) :=
  match field with
  | "RES" | "%MEM" => pure fun a b => decide (a.rss ≥ b.rss)
  | "PID" => pure fun a b => decide (a.pid ≥ b.pid)
  | "PPID" => pure fun a b => decide (a.ppid.toNat?.getD 0 ≥ b.ppid.toNat?.getD 0)
  | "COMMAND" => pure fun a b => decide (a.name ≥ b.name)
  | _ => throw (IO.userError s!"unrecognized field name '{field}'")

/-- Print one snapshot, largest RSS first by default. Repeated PID lists combine,
and PID 0 selects top itself. A leading '+' sorts descending and '-' ascending. -/
def runTop : Applet := linuxApplet
    "top [-b] [-n 1] [-o [+|-]RES|%MEM|PID|PPID|COMMAND] [-p PID[,PID...]]..." fun args => do
  let self := (← IO.Process.getPID).toNat
  let mut rest := args
  let mut ids : List Nat := []
  let mut order ← topOrder "RES"
  let mut ascending := false
  repeat
    match rest with
    | [] => break
    | "-b" :: tail | "-n" :: "1" :: tail => rest := tail
    | "-o" :: value :: tail | "--sort-override" :: value :: tail =>
        let signed := value.startsWith "+" || value.startsWith "-"
        if signed then ascending := value.startsWith "-"
        order ← topOrder (if signed then (value.drop 1).copy else value)
        rest := tail
    | "-p" :: value :: tail | "--pid" :: value :: tail =>
        for item in value.splitOn "," do
          let pid ← number item
          let pid := if pid == 0 then self else pid
          ids := pid :: ids
        rest := tail
    | arg :: tail =>
        if arg.startsWith "-o" && arg != "-o" then
          rest := "-o" :: (arg.drop 2).copy :: tail
        else if arg.startsWith "--sort-override=" then
          rest := "-o" :: (arg.drop "--sort-override=".length).copy :: tail
        else usageError
  let tasks ← processes
  let tasks := if ids.isEmpty then tasks else tasks.filter (fun row => ids.contains row.pid)
  IO.println s!"Tasks: {tasks.length}    Load: {← textAt "/proc/loadavg"}"
  IO.println processHeader
  let sorted := tasks.mergeSort fun a b => if ascending then order b a else order a b
  for row in sorted do IO.println (processColumns row)
  return exitOk

abbrev TopApplet := AppletTag "top" runTop

end Lutils
