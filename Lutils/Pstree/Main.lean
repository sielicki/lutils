-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ascii
import Lutils.Shared.LinuxProcess
import Lutils.Shared.Octal
import Lutils.Shared.TextApplet
import Std.Data.HashMap

namespace Lutils

open Linux

private def processLabel (row : ProcessRow) (showPid : Bool) : String := Id.run do
  let mut out := ""
  for b in row.name.toUTF8 do
    if b == '\\'.toNat.toUInt8 then out := out ++ "\\\\"
    else if Ascii.isPrintable b then out := out.push (Char.ofNat b.toNat)
    else
      let digits := String.ofList (Nat.toDigits Octal.radix b.toNat)
      out := out.push '\\' ++ padLeft Octal.byteDigits '0' digits
  return if showPid then out ++ s!"({row.pid})" else out

#guard processLabel ⟨7, "a\\b ~", "S", "1", "0", 0⟩ false == "a\\\\b ~"
#guard processLabel ⟨42, "\t7\x7fé", "S", "1", "0", 0⟩ true == "\\0117\\177\\303\\251(42)"

private structure ProcessBranch where
  row : ProcessRow
  lead : String := ""
  indent : String := ""

private def printProcesses (root : ProcessRow) (snapshot : List ProcessRow)
    (showPid : Bool) : IO Unit := do
  let mut children : Std.HashMap Nat (List ProcessRow) := {}
  for row in snapshot do
    let some parent := row.ppid.toNat? | continue
    children := children.insert parent (row :: children.getD parent [])
  let mut todo : List ProcessBranch := [{ row := root }]
  while !todo.isEmpty do
    let branch :: rest := todo | break
    todo := rest
    let label := processLabel branch.row showPid
    let next := children.getD branch.row.pid []
    -- A procfs walk can span a PID reuse. Never expand a parent twice.
    children := children.erase branch.row.pid
    putStr (branch.lead ++ label)
    if next.isEmpty then
      putStr "\n"
      continue
    let sorted := next.mergeSort fun a b =>
      if a.name == b.name then a.pid ≤ b.pid else a.name < b.name
    let gap := branch.indent ++ TextApplet.spaces (label.length + 1)
    let count := sorted.length
    let mut index := count
    for child in sorted.reverse do
      index := index - 1
      let finalChild := index + 1 == count
      let connector :=
        if count == 1 then "---"
        else if index == 0 then "-+-"
        else gap ++ (if finalChild then "`-" else "|-")
      let indent := gap ++ (if finalChild then "  " else "| ")
      todo := { row := child, lead := connector, indent } :: todo

def runPstree : Applet := linuxApplet "pstree [-p] [PID]" fun args => do
  let opts ← TextApplet.parse args ["-p"] []
  let pid ← match opts.operands with
    | [] => pure 1
    | [value] => number value
    | _ => usageError
  let snapshot ← processes
  if let some root := snapshot.find? (·.pid == pid) then
    printProcesses root snapshot (opts.has "-p")
  return exitOk

abbrev PstreeApplet := AppletTag "pstree" runPstree

end Lutils
