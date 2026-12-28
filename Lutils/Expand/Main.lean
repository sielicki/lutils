-- SPDX-License-Identifier: Apache-2.0
/- Bounded, pure expansion of tab characters. -/
import Lutils.Shared.Ascii
import Lutils.Shared.Common
import Lutils.Shared.TabColumns
import Lutils.Shared.Locale
import Lutils.Shared.TabStops

namespace Lutils

structure ExpandOptions where
  stops : ExpandStops := .periodic TabWidth.eight
  initialOnly : Bool := false
  files : List String := []

private def expandParse (args : List String) : Except String ExpandOptions :=
  go {} false args
where
  go (opts : ExpandOptions) (literal : Bool) : List String → Except String ExpandOptions
    | [] => .ok opts
    | arg :: rest =>
      if literal then go { opts with files := opts.files ++ [arg] } true rest
      else if arg == "--" then go opts true rest
      else if arg == "-" || !arg.startsWith "-" then
        go { opts with files := opts.files ++ [arg] } false rest
      else if arg == "--initial" then go { opts with initialOnly := true } false rest
      else if arg == "--tabs" || arg == "-t" then
        match rest with
        | [] => .error s!"option '{arg}' requires an argument"
        | value :: tail =>
            (parseExpandStops value).bind fun stops =>
              go { opts with stops := stops } false tail
      else if arg.startsWith "--tabs=" then
        (parseExpandStops (arg.drop "--tabs=".length).toString).bind fun stops =>
          go { opts with stops := stops } false rest
      else if arg.startsWith "--" then .error s!"unrecognized option '{arg}'"
      else if arg.toList.length > 1 && (arg.toList[1]!).isDigit then
        (parseExpandStops (arg.drop 1).toString).bind fun stops =>
          go { opts with stops := stops } false rest
      else
        match short opts (arg.drop 1).toString.toList with
        | .ok next => go next false rest
        | .error message => .error message
  short (opts : ExpandOptions) : List Char → Except String ExpandOptions
    | [] => .ok opts
    | 'i' :: tail => short { opts with initialOnly := true } tail
    | 't' :: tail => (parseExpandStops (String.ofList tail)).map fun stops =>
        { opts with stops := stops }
    | c :: _ => .error s!"invalid option -- '{c}'"

/-- Expansion state keeps leading-blank status apart from display columns. -/
structure ExpandState where
  column : Nat := 0
  initial : Bool := true
  utf8 : TabUtf8 := {}

private def ExpandState.advanceNonTab (state : ExpandState) (byte : UInt8)
    (unicode : Bool) : ExpandState :=
  let next := TabColumnState.advanceNonTab ⟨state.column, state.utf8⟩ byte unicode
  let initial := byte == Ascii.Control.lf.byte || (state.initial && byte == ' '.toNat.toUInt8)
  { column := next.column, utf8 := next.utf8, initial }

/-- Return both the updated cursor and the space count covering the same cells. -/
private def ExpandState.advanceTab (state : ExpandState) (stops : ExpandStops) : ExpandState × Nat :=
  let column := state.utf8.finishColumn state.column
  let next := stops.next column
  ({ column := next, initial := state.initial }, next - column)

private theorem ExpandState.advanceTab_exact (state : ExpandState) (stops : ExpandStops) :
    state.utf8.finishColumn state.column + (state.advanceTab stops).2 =
      (state.advanceTab stops).1.column :=
  Nat.add_sub_of_le (Nat.le_of_lt (stops.next_gt _))

/-- Expand one bounded chunk without decoding or changing its output bytes. -/
def expandChunk (opts : ExpandOptions) (unicode : Bool)
    (state : ExpandState) (input : ByteArray) : ExpandState × ByteArray := Id.run do
  let mut current := state
  let mut output := ByteArray.empty
  for h : i in [:input.size] do
    let byte := input[i]'h.2.1
    if byte == Ascii.Control.ht.byte then
      let (next, count) := current.advanceTab opts.stops
      if !opts.initialOnly || current.initial then
        for _ in [:count] do output := output.push ' '.toNat.toUInt8
      else output := output.push byte
      current := next
    else
      output := output.push byte
      current := current.advanceNonTab byte unicode
  return (current, output)

/-- An empty chunk does not change the column or emit bytes. -/
theorem expandChunk_empty (opts : ExpandOptions) (unicode : Bool)
    (state : ExpandState) : expandChunk opts unicode state ByteArray.empty =
      (state, ByteArray.empty) := by simp [expandChunk]

-- A tab terminates an unfinished UTF-8 sequence even across two reads.
#guard
  let opts : ExpandOptions := { stops := .periodic ⟨4, by decide⟩ }
  let (s, a) := expandChunk opts true {} ⟨#[0xf0, 0x9f]⟩
  let (t, b) := expandChunk opts true s ⟨#[9]⟩
  a ++ b == ⟨#[0xf0, 0x9f, 32, 32]⟩ && t.column == 4

#guard
  let opts : ExpandOptions := { initialOnly := true, stops := .periodic ⟨2, by decide⟩ }
  let (_, out) := expandChunk opts true {} ⟨#[0xff, 9, 10, 9, 0, 9]⟩
  out == ⟨#[0xff, 9, 10, 32, 32, 0, 9]⟩

/-- `expand [OPTION]... [FILE]...`: pure chunk transformation over bounded I/O. -/
def runExpand : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "expand [OPTION]... [FILE]..." args then
    return code
  let opts ← match expandParse args with
    | .ok value => pure value
    | .error message => reportError prog message; return exitFail
  let unicode ← unicodeLocale
  let paths := if opts.files.isEmpty then ["-"] else opts.files
  let mut failed := false
  let chunk : ByteChunkSize := .sixtyFourKiB
  for path in paths do
    try
      let transducer : ByteStreamTransducer ExpandState Unit :=
        { initial := {}
          step := expandChunk opts unicode
          finish := fun _ => (ByteArray.empty, ()) }
      discard <| runByteStream path chunk transducer
    catch error =>
      reportFileError prog path error
      failed := true
  return if failed then exitFail else exitOk

/-- Standalone entry point for `expand`. -/
abbrev ExpandApplet := AppletTag "expand" runExpand

end Lutils
