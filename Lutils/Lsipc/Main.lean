-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

-- Validate names independently of which columns this applet can render.
private def ipcColumnGroup : String → Option String
  | "ID" | "KEY" | "OWNER" | "PERMS" | "CUID" | "CUSER" | "CGID" | "CGROUP"
  | "UID" | "USER" | "GID" | "GROUP" | "CTIME" => some "common"
  | "MSGS" | "USEDBYTES" | "SEND" | "RECV" | "LSPID" | "LRPID" => some "msg"
  | "SIZE" | "NATTCH" | "STATUS" | "ATTACH" | "DETACH" | "COMMAND" | "CPID" | "LPID" =>
      some "shm"
  | "NSEMS" | "OTIME" => some "sem"
  | "RESOURCE" | "DESCRIPTION" | "LIMIT" | "USED" | "USE%" => some "global"
  | _ => none

private def printIpcColumns (table output : String) (noHeadings : Bool) : IO UInt32 := do
  let names := output.splitOn ","
  let columns := names.map String.toUpper
  for (col, i) in columns.zipIdx do
    -- util-linux reserves two slots per supported System V and summary column.
    if i >= 2 * 34 || col.isEmpty then return exitFail
    -- util-linux prints the remainder of the argument starting at the bad name.
    let rest := fun (_ : Unit) => ",".intercalate (names.drop i)
    let some group := ipcColumnGroup col
      | throw (IO.userError s!"unknown column: {rest ()}")
    if group != "common" && group != table then
      throw (IO.userError s!"column {rest ()} does not apply to the specified IPC")
  if table == "global" then usageError
  let header :: lines ← rows ("/proc/sysvipc/" ++ table) | usageError
  let fields := wordsOf header
  let indices : List Nat ← columns.mapM fun col => do
    let field ← match col with
      | "ID" => pure (if table == "msg" then "msqid" else table ++ "id")
      | "MSGS" => pure "qnum"
      | "UID" | "GID" | "CUID" | "CGID" | "NSEMS" | "NATTCH"
      | "LSPID" | "LRPID" | "CPID" | "LPID" => pure col.toLower
      | _ => throw (IO.userError s!"unsupported column: {col}")
    unless fields.contains field do throw (IO.userError s!"missing field: {field}")
    pure (fields.idxOf field)
  if lines.isEmpty then return exitOk
  let data := lines.map fun line =>
    let values := wordsOf line
    indices.map fun i => (values[i]?).getD ""
  let widths := data.foldl (fun widths row =>
    List.zipWith max widths (row.map String.length)) (columns.map String.length)
  for row in (if noHeadings then data else columns :: data) do
    let cells := List.zipWith (fun (spec : String × Nat) (value : String) =>
      let (col, width) := spec
      if col == "ID" || col == "MSGS" then
        value ++ String.ofList (List.replicate (width - value.length) ' ')
      else padLeft width ' ' value) (columns.zip widths) row
    IO.println (" ".intercalate cells).trimAsciiEnd.copy
  return exitOk

/-- List System V IPC tables or select numeric columns from a single table. -/
def runLsipc : Applet := linuxApplet "lsipc [--noheadings] [-m|-q|-s] [-o|--output LIST]" fun args => do
  let mut rest := args
  let mut noHeadings := false
  let mut output : Option String := none
  let mut table : Option String := none
  repeat
    match rest with
    | [] => break
    | "--noheadings" :: tail =>
        noHeadings := true
        rest := tail
    | "-o" :: value :: tail | "--output" :: value :: tail =>
        output := some value
        rest := tail
    | arg :: tail =>
        rest := tail
        if arg.startsWith "--output=" then output := some (arg.drop "--output=".length).copy
        else if arg.startsWith "-o" && arg != "-o" then output := some (arg.drop 2).copy
        else
          if table.isSome then usageError
          table ← match arg with
            | "-m" | "--shmems" => pure (some "shm")
            | "-q" | "--queues" => pure (some "msg")
            | "-s" | "--semaphores" => pure (some "sem")
            | _ => usageError
  if let some value := output then
    return ← printIpcColumns (table.getD "global") value noHeadings
  let tables := match table with
    | some name => [name]
    | none => ["shm", "msg", "sem"]
  for name in tables do
    if !noHeadings then IO.println s!"[{name}]"
    let lines ← rows ("/proc/sysvipc/" ++ name)
    for line in (if noHeadings then lines.drop 1 else lines) do
      IO.println (" ".intercalate (wordsOf line))
  return exitOk

abbrev LsipcApplet := AppletTag "lsipc" runLsipc

end Lutils
