-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli
import Lutils.Shared.Linux
import Lutils.Shared.LinuxProcess

namespace Lutils

open Linux

namespace Ps

inductive Column where
  | table | pid | ppid | comm
  deriving DecidableEq

def Column.heading : Column → String
  | .table => processHeader
  | .pid => "PID"
  | .ppid => "PPID"
  | .comm => "COMMAND"

def Column.value (col : Column) (row : ProcessRow) : String :=
  match col with
  | .table => processColumns row
  | .pid => toString row.pid
  | .ppid => row.ppid
  | .comm => row.name

structure Options where
  ids : List Nat
  column : Column
  label : String
  noHeaders : Bool
  deriving DecidableEq

private def invalid := "invalid arguments (see --help)"

private def parseColumn (raw : String) : Except String (Column × String) := do
  let (name, suffix) := raw.toList.span (· != '=')
  let col : Column ← match String.ofList name with
    | "pid" => pure .pid
    | "ppid" => pure .ppid
    | "comm" => pure .comm
    | _ => throw invalid
  return (col, if suffix.isEmpty then col.heading else String.ofList suffix.tail)

open scoped TextApplet in
def parse (args : List String) : Except String Options := do
  let opts ← (cli% args ["-e", "-A", "--no-headers", "-p" : required, "--pid" : required,
    "-o" : required]).mapError (fun _ => invalid)
  unless opts.operands.isEmpty do throw invalid
  let (selection, format) := opts.options.partition (·.1 != "-o")
  let (column, label) ← match format with
    | [] => pure (Column.table, processHeader)
    | [(_, raw)] => parseColumn raw
    | _ => throw invalid
  let ids ← match selection with
    | [] => pure []
    | [(_, raw)] => do
      if opts.has "-e" || opts.has "-A" then throw invalid
      (raw.splitOn ",").mapM parseNumber
    | _ => throw invalid
  return ⟨ids, column, label, opts.has "--no-headers"⟩

private def fallbackPidDigits : Nat := 5

/-- pid_max is exclusive. Use the procps fallback if it is unavailable. -/
def pidWidth (limit : Option String) (heading label : String) : Nat :=
  let digits := match limit.bind String.toNat? with
    | some (n + 1) => (toString n).length
    | _ => fallbackPidDigits
  max digits (max heading.utf8ByteSize label.utf8ByteSize)

def align (width : Nat) (s : String) : String :=
  String.ofList (List.replicate (width - s.utf8ByteSize) ' ') ++ s

/-- Numeric output fills its column and a wider ID is never truncated. -/
theorem align_length (width : Nat) (s : String) (ascii : s.utf8ByteSize = s.length) :
    (align width s).length = max width s.length := by
  simp [align, ascii] <;> omega

#guard parse ["--no-headers", "-p", "1", "-o", "pid"] = .ok ⟨[1], .pid, "PID", true⟩
#guard parse ["--pid=1,1", "-o", "comm="] = .ok ⟨[1, 1], .comm, "", false⟩
#guard parse ["-o", "pid=ID", "--pid", "1"] = .ok ⟨[1], .pid, "ID", false⟩
#guard parse ["-o", "pid", "-o", "comm"] = .error invalid
#guard pidWidth (some "100000") "PID" "" == 5
#guard pidWidth (some "4194304") "PID" "ID" == 7
#guard pidWidth none "PID" "" == 5
#guard pidWidth none "PPID" "PARENT" == 6
#guard align 5 "ID" == "   ID"
#guard align 5 "1" == "    1"

def listProcesses (prog : String) (args : List String) : IO UInt32 := do
  let opts ← IO.ofExcept (parse args)
  -- The BusyBox minips alias keeps its compact, unpadded fields.
  let width ← match prog, opts.column with
    | "ps", .pid | "ps", .ppid => do
      let limit ← (kernelValue "pid_max").toBaseIO
      pure (pidWidth limit.toOption opts.column.heading opts.label)
    | _, _ => pure 0
  if !opts.noHeaders && !opts.label.isEmpty then IO.println (align width opts.label)
  let mut found := false
  for row in ← processes do
    -- procps emits one row per occurrence in the selection list.
    let copies := if opts.ids.isEmpty then 1 else opts.ids.count row.pid
    for _ in [:copies] do
      found := true
      IO.println (align width (opts.column.value row))
  return if found then exitOk else exitFail

end Ps

/-- Select processes and optionally show a single column. An empty label or
`--no-headers` suppresses the header without changing numeric padding. -/
def runPs : Applet := fun prog =>
  linuxApplet "ps [-e|-A|(-p|--pid) PID[,PID...]] [--no-headers] [-o (pid|ppid|comm)[=LABEL]]"
    (Ps.listProcesses prog) prog

abbrev PsApplet := AppletTag "ps" runPs

end Lutils
