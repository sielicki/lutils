-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.LinuxProcess

namespace Lutils

open Linux

/-- List processes, optionally selecting a single headerless field with `-o`. -/
def runPs : Applet := linuxApplet "ps [-e|-A|-p PID[,PID...]] [-o pid=|ppid=|comm=]" fun args => do
  let (selection, format) := match args with
    | "-p" :: ids :: rest => (some ids, rest)
    | "-e" :: rest | "-A" :: rest => (none, rest)
    | rest => (none, rest)
  unless [[], ["-o", "pid="], ["-o", "ppid="], ["-o", "comm="]].contains format do usageError
  let ids ← match selection with
    | some list => (list.splitOn ",").mapM number
    | none => pure []
  let mut found := false
  if format.isEmpty then IO.println processHeader
  for row in ← processes do
    -- procps emits one row per occurrence in the selection list.
    let copies := if ids.isEmpty then 1 else ids.count row.pid
    for _ in [:copies] do
      found := true
      match format with
      | ["-o", "pid="] => IO.println row.pid
      | ["-o", "ppid="] => IO.println row.ppid
      | ["-o", "comm="] => IO.println row.name
      | _ => IO.println (processColumns row)
  return if found then exitOk else exitFail

abbrev PsApplet := AppletTag "ps" runPs

end Lutils
