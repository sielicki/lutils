-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli
import Lutils.Shared.DelimitedReader
import Lutils.Shared.PipeReader
import Lutils.Shared.TextApplet

namespace Lutils

namespace Awk

open TextApplet

inductive Source where
  | script (text : String)
  | file (path : String)
  deriving BEq

def options (args : List String) : Except String (UInt8 × Source × List String) := do
  let opts ← cli% args ["-F" : required, "-f" : required]
  let sep := opts.get "-F" " "
  let [separator] := (if sep == "\\t" then "\t" else sep).toUTF8.toList
    | throw "expected a single-byte field separator"
  if opts.options.any (fun p => p.1 == "-f") then
    return (separator, .file (opts.get "-f" ""), opts.operands)
  let program :: inputs := opts.operands | throw "missing program"
  return (separator, .script program, inputs)

inductive Item where
  | column (index : Nat)
  | finalColumn | nf | nr | fnr | filename

private def parseItem (raw : String) : Except String Item := do
  match raw.trimAscii.copy with
  | "$NF" => return .finalColumn
  | "NF" => return .nf
  | "NR" => return .nr
  | "FNR" => return .fnr
  | "FILENAME" => return .filename
  | item =>
    unless item.startsWith "$" do throw "expected a field reference"
    return .column (← parseNatural (item.drop 1).copy)

structure Program where
  selectRow : Nat → Nat → Nat → Bool
  items : List Item

def parseProgram (script : String) : Except String Program := do
  let [condition, action] := script.trimAscii.copy.splitOn "{"
    | throw "expected one print action"
  unless action.endsWith "}" do throw "missing closing brace"
  let body := (action.dropEnd 1).trimAscii.copy
  let body := if body.endsWith ";" then (body.dropEnd 1).trimAscii.copy else body
  unless body.startsWith "print" do throw "expected print"
  let tail := (body.drop 5).copy
  if let c :: _ := tail.toList then
    unless isAsciiSpace c || c == '$' do throw "expected space after print"
  let args := tail.trimAscii.copy
  let items ← if args.isEmpty then pure [] else (args.splitOn ",").mapM parseItem
  match condition.trimAscii.copy.splitOn "==" with
  | [""] => return ⟨fun _ _ _ => true, items⟩
  | ["NF"] => return ⟨fun _ _ nf => nf != 0, items⟩
  | [key, rhs] =>
    let n ← parseNatural rhs.trimAscii.copy
    match key.trimAscii.copy with
    | "NR" => return ⟨fun nr _ _ => nr == n, items⟩
    | "FNR" => return ⟨fun _ fnr _ => fnr == n, items⟩
    | "NF" => return ⟨fun _ _ nf => nf == n, items⟩
    | _ => throw "unsupported condition"
  | _ => throw "unsupported condition"

def fields (line : ByteArray) (separator : UInt8) : Array ByteArray := Id.run do
  let mut start := 0
  let mut columns := #[]
  if line.isEmpty then return columns
  for h : i in [:line.size] do
    let c := line[i]
    if c == separator || (separator == 32 && c == 9) then
      if start < i || separator != 32 then columns := columns.push (line.extract start i)
      start := i + 1
  if start < line.size || separator != 32 then columns := columns.push (line.extract start line.size)
  return columns

private def column (line : ByteArray) (cols : Array ByteArray) : Nat → ByteArray
  | 0 => line
  | n + 1 => cols[n]?.getD ByteArray.empty

/-- Render a print list directly as bytes. A bare print selects the whole record. -/
def render (value : Item → ByteArray) : List Item → ByteArray
  | [] => (value (.column 0)).push 10
  | first :: rest =>
    (rest.foldl (fun out item => out.push 32 ++ value item) (value first)).push 10

/-- Even an empty field retains its separator. No input byte is decoded or dropped. -/
theorem render_spec (value : Item → ByteArray) (first : Item) (rest : List Item) :
    (render value (first :: rest)).data.toList =
      (value first).data.toList ++ rest.flatMap (fun i => 32 :: (value i).data.toList) ++ [10] := by
  have aux (items : List Item) (acc : ByteArray) :
      (items.foldl (fun out item => out.push 32 ++ value item) acc).data.toList =
        acc.data.toList ++ items.flatMap (fun i => 32 :: (value i).data.toList) := by
    induction items generalizing acc with
    | nil => simp
    | cons item items ih =>
      rw [List.foldl_cons, ih]
      simp [List.append_assoc]
  rw [render, ByteArray.data_push, Array.toList_push, aux]

def Program.output (p : Program) (separator : UInt8) (file : String) (nr fnr : Nat)
    (line : ByteArray) : Option ByteArray :=
  let cols := fields line separator
  if p.selectRow nr fnr cols.size then
    let value : Item → ByteArray := fun
      | .column n => column line cols n
      | .finalColumn => column line cols cols.size
      | .nf => (toString cols.size).toUTF8
      | .nr => (toString nr).toUTF8
      | .fnr => (toString fnr).toUTF8
      | .filename => file.toUTF8
    some (render value p.items)
  else none

#guard (options ["-F\\t", "-f", "code", "--", "-x"]).toOption == some (9, .file "code", ["-x"])
#guard (options ["-F::", "{print}"]).toOption.isNone
#guard (parseProgram "{printNR}").toOption.isNone
#guard (parseProgram "{print $1,}").toOption.isNone
#guard (parseProgram "NR == 2 {print $2, $NF;}").toOption.bind
  (·.output 58 "-" 2 1 "a::b".toUTF8) == some " b\n".toUTF8
#guard (parseProgram "NF {print}").toOption.bind
  (·.output 32 "-" 1 1 " \t".toUTF8) == none
#guard (parseProgram "{print $NF}").toOption.bind
  (·.output 32 "-" 1 1 " \t".toUTF8) == some " \t\n".toUTF8

end Awk

private def awkReader (file : String) : IO DelimitedReader := do
  if file == "-" then
    let stdin ← IO.getStdin
    return { handle := { stdin with read := fun _ => readPipeChunk } }
  let path : System.FilePath := file
  let md ← path.metadata
  if md.type == .dir then throw (IO.userError "Is a directory")
  let handle ← IO.FS.Handle.mk path .read
  -- Buffered reads on a FIFO can wait for the entire request while the
  -- writer waits for our output. Request a single byte on nonregular paths.
  return { handle := IO.FS.Stream.ofHandle handle,
           chunkSize := if md.type == .file then ByteChunkSize.fourMiB.value else 1 }

def runAwk : Applet := TextApplet.run "awk [-F SEP] (PROGRAM | -f FILE) [INPUT]..." fun args => do
  let (separator, source, files) ← IO.ofExcept (Awk.options args)
  let script ← match source with
    | .script text => pure text
    | .file path => do
      let some text := String.fromUTF8? (← readOperandBytes path)
        | throw (IO.userError "invalid program encoding")
      pure text
  let program ← IO.ofExcept (Awk.parseProgram script)
  let mut nr := 0
  for file in operandsOrStdin files do
    let mut fnr := 0
    let mut reader ← awkReader file
    repeat
      let (next, record) ← reader.next
      reader := next
      let some record := record | break
      nr := nr + 1
      fnr := fnr + 1
      if let some bytes := program.output separator file nr fnr record.bytes then
        writeStdout bytes
  return exitOk

abbrev AwkApplet := AppletTag "awk" runAwk

end Lutils
