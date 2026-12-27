-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet
import Lutils.Shared.PipeReader

namespace Lutils

private inductive AwkItem where
  | column (index : Nat)
  | finalColumn | nf | nr | fnr | filename

private def awkItem (raw : String) : IO AwkItem := do
  match raw.trimAscii.copy with
  | "$NF" => return .finalColumn
  | "NF" => return .nf
  | "NR" => return .nr
  | "FNR" => return .fnr
  | "FILENAME" => return .filename
  | item =>
    unless item.startsWith "$" do throw (IO.userError "expected a field reference")
    return .column (← TextApplet.natural (item.drop 1).copy)

private def awkProgram (script : String) :
    IO ((Nat → Nat → Nat → Bool) × List AwkItem) := do
  let [condition, action] := script.trimAscii.copy.splitOn "{"
    | throw (IO.userError "expected one print action")
  unless action.endsWith "}" do throw (IO.userError "missing closing brace")
  let body := (action.dropEnd 1).trimAscii.copy
  let body := if body.endsWith ";" then (body.dropEnd 1).trimAscii.copy else body
  unless body.startsWith "print" do throw (IO.userError "expected print")
  let tail := (body.drop 5).copy
  if let c :: _ := tail.toList then
    unless isAsciiSpace c || c == '$' do throw (IO.userError "expected space after print")
  let args := tail.trimAscii.copy
  let items ← if args.isEmpty then pure [AwkItem.column 0]
    else (args.splitOn ",").mapM awkItem
  match condition.trimAscii.copy.splitOn "==" with
  | [""] => return (fun _ _ _ => true, items)
  | ["NF"] => return (fun _ _ nf => nf != 0, items)
  | [key, rhs] =>
    let n ← TextApplet.natural rhs.trimAscii.copy
    match key.trimAscii.copy with
    | "NR" => return (fun nr _ _ => nr == n, items)
    | "FNR" => return (fun _ fnr _ => fnr == n, items)
    | "NF" => return (fun _ _ nf => nf == n, items)
    | _ => throw (IO.userError "unsupported condition")
  | _ => throw (IO.userError "unsupported condition")

private def awkFields (line : ByteArray) (separator : UInt8) : Array ByteArray := Id.run do
  let mut start := 0
  let mut fields := #[]
  if line.isEmpty then return fields
  for i in [:line.size] do
    let c := line[i]!
    if c == separator || (separator == 32 && c == 9) then
      if start < i || separator != 32 then fields := fields.push (line.extract start i)
      start := i + 1
  if start < line.size || separator != 32 then fields := fields.push (line.extract start line.size)
  return fields

private def awkPrint (items : List AwkItem) (file : String) (nr fnr : Nat)
    (line : ByteArray) (fields : Array ByteArray) : IO Unit := do
  let mut out := ByteArray.empty
  for item in items, i in [:items.length] do
    if i != 0 then out := out.push 32
    let value := match item with
      | .column 0 => line
      | .column (n + 1) => (fields[n]?).getD ByteArray.empty
      | .finalColumn => fields.back?.getD ByteArray.empty
      | .nf => (toString fields.size).toUTF8
      | .nr => (toString nr).toUTF8
      | .fnr => (toString fnr).toUTF8
      | .filename => file.toUTF8
    out := out ++ value
  writeStdout (out.push 10)

def runAwk : Applet := TextApplet.run "awk [-F SEP] (PROGRAM | -f FILE) [INPUT]..." fun args => do
  let opts ← TextApplet.parse args [] ["-F", "-f"]
  let sep := opts.get "-F" " "
  let [separator] := (if sep == "\\t" then "\t" else sep).toUTF8.toList
    | throw (IO.userError "expected a single-byte field separator")
  let (script, files) ← if opts.options.any (fun p => p.1 == "-f") then do
      let some script := String.fromUTF8? (← readOperandBytes (opts.get "-f" ""))
        | throw (IO.userError "invalid program encoding")
      pure (script, opts.operands)
    else do
      let program :: inputs := opts.operands | throw (IO.userError "missing program")
      pure (program, inputs)
  let (selectRow, items) ← awkProgram script
  let mut nr := 0
  for file in operandsOrStdin files do
    let mut fnr := 0
    -- On stdin avoid waiting for a full block when a producer sends one line.
    let read ← if file == "-" then pure readPipeChunk else operandChunkReader file .fourMiB
    let mut line := ByteArray.empty
    repeat
      let bytes ← read
      if bytes.isEmpty && line.isEmpty then break
      let chunk := if bytes.isEmpty then "\n".toUTF8 else bytes
      for byte in chunk do
        if byte != 10 then
          line := line.push byte
          continue
        nr := nr + 1
        fnr := fnr + 1
        let fields := awkFields line separator
        if selectRow nr fnr fields.size then awkPrint items file nr fnr line fields
        line := ByteArray.empty
      if bytes.isEmpty then break
  return exitOk

abbrev AwkApplet := AppletTag "awk" runAwk

end Lutils
