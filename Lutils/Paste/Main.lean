-- SPDX-License-Identifier: Apache-2.0
/- Streaming, byte-preserving columns and serial records. -/
import Lutils.Shared.Ascii
import Lutils.Shared.DelimitedReader

namespace Lutils

/-- A delimiter is either one byte or no byte (`\\0` in a delimiter list). -/
abbrev PasteDelimiter := Option UInt8

/-- Cycling delimiters always have at least one element. -/
structure PasteDelimiters where
  bytes : Array PasteDelimiter
  nonempty : 0 < bytes.size

def PasteDelimiters.default : PasteDelimiters := ⟨#[some Ascii.Control.ht.byte], by decide⟩

/-- The delimiter at a column boundary, counted from zero. -/
def PasteDelimiters.at (ds : PasteDelimiters) (index : Nat) : PasteDelimiter :=
  ds.bytes[index % ds.bytes.size]'(Nat.mod_lt _ ds.nonempty)

/-- Cycling by a whole list leaves the selected delimiter unchanged. -/
theorem PasteDelimiters.at_cycle (ds : PasteDelimiters) (index : Nat) :
    ds.at (index + ds.bytes.size) = ds.at index := by
  simp [PasteDelimiters.at, Nat.add_mod_right]

inductive PasteMode where
  | parallel | serial
  deriving BEq

structure PasteOptions where
  mode : PasteMode := .parallel
  delimiters : PasteDelimiters := PasteDelimiters.default
  terminator : UInt8 := Ascii.Control.lf.byte
  files : List String := []

/-- In a paste delimiter list, \0 skips a boundary and \a stays a literal
letter. Other unknown escapes also keep the byte after the backslash. -/
private def pasteEscape (byte : UInt8) : PasteDelimiter :=
  let c := Char.ofNat byte.toNat
  if c == '0' then none
  else match Ascii.Control.ofEscape? c with
    | some .bel | none => some byte
    | some control => some control.byte

/-- Interpret GNU delimiter escapes over bytes, preserving arbitrary UTF-8. -/
def pasteParseDelimiters (value : String) : Except String PasteDelimiters := Id.run do
  let mut items : Array PasteDelimiter := #[]
  let mut escaped := false
  for byte in value.toUTF8 do
    if escaped then
      items := items.push (pasteEscape byte)
      escaped := false
    else if byte == '\\'.toNat.toUInt8 then
      escaped := true
    else
      items := items.push (some byte)
  if escaped then
    return .error s!"delimiter list ends with an unescaped backslash: {value}"
  if h : 0 < items.size then return .ok ⟨items, h⟩
  return .ok ⟨#[none], by decide⟩

#guard (pasteParseDelimiters "\\0\\n\\t\\r\\b\\f\\v\\a\\\\").toOption.any fun ds =>
  ds.bytes == #[none, some 10, some 9, some 13, some 8, some 12, some 11, some 97, some 92]
#guard (pasteParseDelimiters "\\é").toOption.any fun ds => ds.bytes == #[some 0xc3, some 0xa9]
#guard (pasteParseDelimiters "\\").toOption.isNone
#guard (pasteParseDelimiters "").toOption.any fun ds => ds.bytes == #[none]

private def pasteParse (args : List String) : Except String PasteOptions :=
  go {} false args
where
  go (opts : PasteOptions) (literal : Bool) : List String → Except String PasteOptions
    | [] => .ok opts
    | arg :: rest =>
      if literal then go { opts with files := opts.files ++ [arg] } true rest
      else if arg == "--" then go opts true rest
      else if arg == "-" || !arg.startsWith "-" then
        go { opts with files := opts.files ++ [arg] } false rest
      else if arg == "--serial" then go { opts with mode := .serial } false rest
      else if arg == "--zero-terminated" then
        go { opts with terminator := Ascii.Control.nul.byte } false rest
      else if arg == "--delimiters" || arg == "-d" then
        match rest with
        | [] => .error s!"option '{arg}' requires an argument"
        | value :: tail =>
            (pasteParseDelimiters value).bind fun ds =>
              go { opts with delimiters := ds } false tail
      else if arg.startsWith "--delimiters=" then
        let value := (arg.drop "--delimiters=".length).toString
        (pasteParseDelimiters value).bind fun ds =>
          go { opts with delimiters := ds } false rest
      else if arg.startsWith "--" then .error s!"unrecognized option '{arg}'"
      else if arg.endsWith "d" then
        match short opts ((arg.drop 1).toString.toList.dropLast) with
        | .error message => .error message
        | .ok next =>
            match rest with
            | [] => .error "option requires an argument -- 'd'"
            | value :: tail =>
                (pasteParseDelimiters value).bind fun ds =>
                  go { next with delimiters := ds } false tail
      else
        match short opts (arg.drop 1).toString.toList with
        | .ok next => go next false rest
        | .error message => .error message
  short (opts : PasteOptions) : List Char → Except String PasteOptions
    | [] => .ok opts
    | 's' :: tail => short { opts with mode := .serial } tail
    | 'z' :: tail => short { opts with terminator := Ascii.Control.nul.byte } tail
    | 'd' :: tail =>
        (pasteParseDelimiters (String.ofList tail)).map fun ds =>
          { opts with delimiters := ds }
    | c :: _ => .error s!"invalid option -- '{c}'"

/-- Append an optional delimiter without allocating an intermediate array. -/
def PasteDelimiter.append (delimiter : PasteDelimiter) (output : ByteArray) : ByteArray :=
  match delimiter with
  | none => output
  | some byte => output.push byte

theorem PasteDelimiter.append_none (output : ByteArray) :
    PasteDelimiter.append none output = output := rfl

/-- Advance one column even when its source has ended. The index survives buffer flushes. -/
@[inline] private def pasteStep (ds : PasteDelimiters) (state : Nat × ByteArray)
    (record : Option DelimitedRecord) : Nat × ByteArray :=
  let out := match state.1 with
    | 0 => state.2
    | i + 1 => (ds.at i).append state.2
  let bytes := match record with
    | none => out
    | some r => out.fastAppend r.bytes
  (state.1 + 1, bytes)

/-- One parallel output row. Missing cells still occupy their column. -/
def pasteRow (delimiters : PasteDelimiters) (terminator : UInt8)
    (records : Array (Option DelimitedRecord)) (output : ByteArray) : ByteArray :=
  (records.foldl (pasteStep delimiters) (0, output)).2.push terminator

/-- The bytes of an indexed cell, including the boundary before it. -/
def PasteDelimiters.cellBytes (ds : PasteDelimiters)
    (cell : Option DelimitedRecord × Nat) : List UInt8 :=
  let boundary := match cell.2 with
    | 0 => []
    | i + 1 => (ds.at i).toList
  boundary ++ cell.1.toList.flatMap (fun r => r.bytes.data.toList)

/-- A row appends the indexed cells in order and one final terminator. -/
theorem pasteRow_spec (ds : PasteDelimiters) (term : UInt8)
    (records : Array (Option DelimitedRecord)) (out : ByteArray) :
    (pasteRow ds term records out).data.toList =
      out.data.toList ++ records.toList.zipIdx.flatMap ds.cellBytes ++ [term] := by
  have aux (cells : List (Option DelimitedRecord)) (state : Nat × ByteArray) :
      (cells.foldl (pasteStep ds) state).2.data.toList =
        state.2.data.toList ++ (cells.zipIdx state.1).flatMap ds.cellBytes := by
    induction cells generalizing state with
    | nil => simp
    | cons record rest ih =>
      rw [List.foldl_cons, ih]
      obtain ⟨index, buffer⟩ := state
      cases index with
      | zero => cases record <;> simp [pasteStep, PasteDelimiters.cellBytes]
      | succ i =>
        cases record <;> cases h : ds.at i <;>
          simp [pasteStep, PasteDelimiters.cellBytes, h, PasteDelimiter.append]
  rw [pasteRow, ← Array.foldl_toList, ByteArray.data_push, Array.toList_push, aux]

/-- A single record needs no delimiter. -/
theorem pasteRow_single (ds : PasteDelimiters) (term : UInt8)
    (record : DelimitedRecord) (out : ByteArray) :
    pasteRow ds term #[some record] out = (out.fastAppend record.bytes).push term := by
  simp [pasteRow, pasteStep]

#guard match pasteParseDelimiters ",\\0:" with
  | .ok ds =>
    pasteRow ds 10 #[none, some ⟨"b".toUTF8⟩, some ⟨"c".toUTF8⟩, none, some ⟨"e".toUTF8⟩]
      "p".toUTF8 == "p,bc:,e\n".toUTF8
  | .error _ => false
#guard pasteRow .default 0 #[some ⟨ByteArray.mk #[255]⟩, none, some ⟨"\n".toUTF8⟩]
  ByteArray.empty == ByteArray.mk #[255, 9, 9, 10, 0]

structure PasteSource where
  path : String
  reader : DelimitedReader

private def pasteOpen (path : String) (terminator : UInt8) (chunkSize : USize) :
    IO PasteSource := do
  let handle ← if path == "-" then IO.getStdin
    else IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk path .read
  return { path := path, reader := { handle := handle, terminator := terminator,
                                     chunkSize := chunkSize } }

private def pasteReportFileError (prog path : String) (error : IO.Error) : IO Unit :=
  match error with
  | .inappropriateType _ Errno.eisdir _ => reportError prog s!"{path}: Is a directory"
  | _ => reportFileError prog path error

private def pasteSerial (source : PasteSource) (opts : PasteOptions)
    (output : IO.FS.Stream) : IO Unit := do
  let mut reader := source.reader
  let mut row := (0, ByteArray.empty)
  repeat
    let (next, record) ← reader.next
    reader := next
    let some record := record | break
    row := pasteStep opts.delimiters row (some record)
    if row.2.size >= ByteChunkSize.sixtyFourKiB.value.toNat then
      output.write row.2
      row := (row.1, ByteArray.empty)
  output.write (row.2.push opts.terminator)

private def pasteParallel (initial : Array PasteSource) (opts : PasteOptions)
    (prog : String) (output : IO.FS.Stream) : IO Bool := do
  let mut sources := initial
  let mut buffer := ByteArray.empty
  let mut failed := false
  repeat
    let mut records : Array (Option DelimitedRecord) := #[]
    let mut nextSources : Array PasteSource := #[]
    for h : i in [:sources.size] do
      let source := sources[i]'h.2.1
      let (reader, record) ← try source.reader.next catch error => do
        pasteReportFileError prog source.path error
        failed := true
        let oldReader := source.reader
        let endedReader : DelimitedReader :=
          { handle := oldReader.handle, ended := true,
            terminator := oldReader.terminator, chunkSize := oldReader.chunkSize }
        pure (endedReader, none)
      nextSources := nextSources.push { source with reader := reader }
      records := records.push record
    sources := nextSources
    if !records.any Option.isSome then break
    buffer := pasteRow opts.delimiters opts.terminator records buffer
    if buffer.size >= ByteChunkSize.sixtyFourKiB.value.toNat then
      output.write buffer
      buffer := ByteArray.empty
  if !buffer.isEmpty then output.write buffer
  return failed

/-- `paste [OPTION]... [FILE]...`: stream records with bounded input and output. -/
def runPaste : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "paste [OPTION]... [FILE]..." args then
    return code
  let opts ← match pasteParse args with
    | .ok opts => pure opts
    | .error message =>
        reportError prog message
        return exitFail
  let paths := if opts.files.isEmpty then ["-"] else opts.files
  -- Readers sharing stdin must never read ahead into another column's record.
  let chunkSize : USize := if paths.count "-" > 1 then 1 else ByteChunkSize.sixtyFourKiB.value
  let output ← IO.getStdout
  let mut failed := false
  match opts.mode with
  | .serial =>
      for path in paths do
        let source? ←
          try some <$> pasteOpen path opts.terminator chunkSize
          catch error => do
            pasteReportFileError prog path error
            failed := true
            pure none
        if let some source := source? then
          try pasteSerial source opts output
          catch error => do
            pasteReportFileError prog path error
            output.write (ByteArray.mk #[opts.terminator])
            failed := true
  | .parallel =>
      let mut sources : Array PasteSource := #[]
      for path in paths do
        try
          let source ← pasteOpen path opts.terminator chunkSize
          sources := sources.push source
        catch error =>
          pasteReportFileError prog path error
          failed := true
      if !failed && !sources.isEmpty then
        if ← pasteParallel sources opts prog output then failed := true
  output.flush
  return if failed then exitFail else exitOk

/-- Standalone entry point for `paste`. -/
abbrev PasteApplet := AppletTag "paste" runPaste

end Lutils
