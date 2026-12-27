-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

private def defaultLsnsColumns := ["TYPE", "PID"]

private def lsnsColumns (output : String) : IO (Option (List String)) := do
  let append := output.startsWith "+"
  let list := if append then (output.drop 1).copy else output
  let mut remaining := list.splitOn ","
  let mut columns := if append then defaultLsnsColumns.reverse else []
  repeat
    match remaining with
    | [] => break
    | name :: tail =>
        let column := name.toUpper
        -- util-linux reports the unparsed suffix, including any following columns.
        if tail == [""] || (!name.isEmpty && !defaultLsnsColumns.contains column) then
          throw (IO.userError ("unknown column: " ++ ",".intercalate remaining))
        if name.isEmpty then return none
        columns := column :: columns
        remaining := tail
  return some columns.reverse

/-- List namespaces for one task (default: self). Repeat -t or --type to select multiple types. -/
def runLsns : Applet := linuxApplet
    "lsns [-p PID] [-t TYPE | --type TYPE]... [-o LIST | --output LIST] (columns: TYPE,PID)" fun args => do
  let mut task : Option Nat := none
  let mut types : List String := []
  let mut output := ",".intercalate defaultLsnsColumns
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
    | "-o" :: arg :: tail | "--output" :: arg :: tail =>
        output := arg
        rest := tail
    | arg :: tail =>
        if arg.startsWith "--type=" then types := (arg.drop 7).copy :: types
        else if arg.startsWith "-t" && arg != "-t" then types := (arg.drop 2).copy :: types
        else if arg.startsWith "--output=" then output := (arg.drop 9).copy
        else if arg.startsWith "-o" && arg != "-o" then output := (arg.drop 2).copy
        else usageError
        rest := tail
  let namespaceTypes := ["mnt", "net", "ipc", "user", "pid", "uts", "cgroup", "time"]
  for name in types do
    unless namespaceTypes.contains name do
      throw (IO.userError s!"unknown namespace type: {name}")
  let some columns ← lsnsColumns output | return exitFail
  let pid := task.getD (← IO.Process.getPID).toNat
  let names ← entries s!"/proc/{pid}/ns"
  let selected := if types.isEmpty then namespaceTypes else types
  IO.println (" ".intercalate columns)
  for name in names do
    if selected.contains name then
      IO.println (" ".intercalate (columns.map fun col => if col == "TYPE" then name else toString pid))
  return exitOk

abbrev LsnsApplet := AppletTag "lsns" runLsns

end Lutils
