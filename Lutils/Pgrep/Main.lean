-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux
import Lutils.Shared.LinuxProcess
import Lutils.Grep.Regex

namespace Lutils

open Linux

/-- Match process names, optionally limiting results to direct children of the
    PIDs given by `-P` or `--parent`. A parent list can be used without a pattern. -/
def runPgrep : Applet := linuxApplet "pgrep [-x] [-l] [-c] [-P PID[,PID...]] [PATTERN]" fun args => do
  let mut rest := args
  let mut parents : List String := []
  let mut exactName := false
  let mut listName := false
  let mut countOnly := false
  repeat
    match rest with
    | "-x" :: tail => exactName := true; rest := tail
    | "-l" :: tail => listName := true; rest := tail
    | "-c" :: tail => countOnly := true; rest := tail
    | "-P" :: ids :: tail | "--parent" :: ids :: tail =>
        let pids ← (ids.splitOn ",").mapM number
        parents := pids.map toString ++ parents
        rest := tail
    | _ => break
  let pattern ← match rest with
    | [] => if parents.isEmpty then usageError else pure ".*"
    | [arg] => if arg.startsWith "-" then usageError else pure arg
    | _ => usageError
  let regex ← match grepCompileRegex true pattern.toUTF8 with
    | .ok value => pure value
    | .error msg => throw (IO.userError msg)
  let self := (← IO.Process.getPID).toNat
  let mut count := 0
  for row in ← processes do
    if row.pid == self then continue
    if !parents.isEmpty && !parents.contains row.ppid then continue
    let bytes := row.name.toUTF8
    let ok := if exactName then
      ({regex with startAnchor := true, endAnchor := true} : GrepRegex).matches bytes
      else regex.matches bytes
    if ok then
      count := count + 1
      unless countOnly do
        IO.println (if listName then s!"{row.pid} {row.name}" else toString row.pid)
  -- Like procps, warn only after a failed search. A long regex can still
  -- match a short name, and procps exempts alternation and bracket patterns.
  if count == 0 && pattern.utf8ByteSize > 15 && !pattern.contains '|' && !pattern.contains '[' then
    reportError "pgrep" ("pattern that searches for process name longer than 15 characters " ++
      "will result in zero matches\nTry `pgrep -f' option to match against the complete command line.")
  if countOnly then IO.println count
  return if count == 0 then exitFail else exitOk

abbrev PgrepApplet := AppletTag "pgrep" runPgrep

end Lutils
