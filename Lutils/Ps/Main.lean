import Lutils.Shared.Linux
import Lutils.Shared.LinuxProcess

namespace Lutils

open Linux

def runPs : Applet := linuxApplet "ps [-e] [-p PID[,PID...]] [-o pid=|comm=]" fun args => do
  let (selection, format) := match args with
    | "-p" :: ids :: rest => (some ids, rest)
    | "-e" :: rest | "-A" :: rest => (none, rest)
    | rest => (none, rest)
  unless [[], ["-o", "pid="], ["-o", "comm="]].contains format do usageError
  let ids ← match selection with
    | some list => (list.splitOn ",").mapM number
    | none => pure []
  let mut found := false
  if format.isEmpty then IO.println processHeader
  for row in ← processes do
    if !ids.isEmpty && !ids.contains row.pid then continue
    found := true
    match format with
    | ["-o", "pid="] => IO.println row.pid
    | ["-o", "comm="] => IO.println row.name
    | _ => IO.println (processColumns row)
  return if found then exitOk else exitFail

abbrev PsApplet := AppletTag "ps" runPs

end Lutils
