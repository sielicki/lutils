-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

private def printLockColumns (columns : List String) (headings : Bool)
    (data : List (List String)) : IO Unit := do
  if data.isEmpty then return
  -- libsmartcols uses the heading as a minimum even with -n. It applies the
  -- column's width hint when the data already fills that minimum.
  let lengths : List Nat := data.foldl (fun widths row =>
    List.zipWith max widths (row.map String.length)) (columns.map fun _ => 0)
  let widths := List.zipWith (fun (name : String) len =>
    let hint := match name with
      | "PID" | "TYPE" | "MODE" => 5
      | "START" | "END" => 10
      | _ => 0
    if len < name.length then name.length else max hint len) columns lengths
  for row in (if headings then columns :: data else data) do
    let cells := List.zipWith (fun (column : String × Nat) (value : String) =>
      let (name, width) := column
      if name == "MODE" then value ++ String.ofList (List.replicate (width - value.length) ' ')
      else padLeft width ' ' value) (columns.zip widths) row
    IO.println (" ".intercalate cells).trimAsciiEnd.copy

/-- List held locks from /proc/locks, optionally selecting output fields. -/
def runLslocks : Applet := linuxApplet "lslocks [-n|--noheadings] [-p|--pid PID] [-o|--output LIST]" fun args => do
  let mut rest := args
  let mut headings := true
  let mut selected : Option String := none
  let mut output : Option String := none
  repeat
    match rest with
    | [] => break
    | "-n" :: tail | "--noheadings" :: tail =>
        headings := false
        rest := tail
    | "-p" :: pid :: tail | "--pid" :: pid :: tail =>
        if selected.isSome then usageError
        selected := some (toString (← number pid))
        rest := tail
    | "-o" :: spec :: tail | "--output" :: spec :: tail =>
        output := some spec
        rest := tail
    | arg :: tail =>
        if arg.startsWith "--output=" then output := some (arg.drop 9).copy
        else if arg.startsWith "-o" && arg != "-o" then output := some (arg.drop 2).copy
        else usageError
        rest := tail

  let mut columns : List String := []
  if let some spec := output then
    -- util-linux reports the unparsed suffix starting at the unknown name.
    let mut remaining := spec
    let supported := ["PID", "TYPE", "MODE", "M", "INODE", "START", "END"]
    for name in spec.splitOn "," do
      -- util-linux 2.39 accepts up to twice its 12 columns, including duplicates.
      if name.isEmpty || columns.length >= 24 then return exitFail
      let col := name.toUpper
      if remaining == name ++ "," || !supported.contains col then
        throw (IO.userError s!"unknown column: {remaining}")
      columns := col :: columns
      remaining := (remaining.drop (name.length + 1)).copy
    columns := columns.reverse
  else if headings then IO.println "PID TYPE MODE DEVICE:INODE START END"

  let mut data : List (List String) := []
  for line in ← rows "/proc/locks" do
    let _ :: kind :: state :: mode :: pid :: inode :: start :: stop :: _ := wordsOf line | continue
    if kind == "->" || (selected.isSome && selected != some pid) then continue
    if output.isNone then
      IO.println s!"{pid} {kind} {mode} {inode} {start} {stop}"
    else
      let row := columns.map fun col =>
        match col with
        | "PID" => pid
        | "TYPE" => kind
        | "MODE" => mode
        | "M" => if state.startsWith "M" then "1" else "0"
        | "INODE" => (inode.splitOn ":").getLast?.getD ""
        | "START" => if start == "EOF" then "0" else start
        | _ => if stop == "EOF" then "0" else stop
      -- util-linux inserts each lock at the front of its list.
      data := row :: data
  if output.isSome then printLockColumns columns headings data
  return exitOk

abbrev LslocksApplet := AppletTag "lslocks" runLslocks

end Lutils
