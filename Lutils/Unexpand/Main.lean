-- SPDX-License-Identifier: Apache-2.0
/- Pure streaming conversion of spaces to tabs. -/
import Lutils.Shared.Ascii
import Lutils.Shared.Common
import Lutils.Shared.TabStops
import Lutils.Shared.TabColumns
import Lutils.Shared.Locale

namespace Lutils

/-- Conversion scope is explicit so `--first-only` can override `--all`. -/
inductive UnexpandScope where
  | leading
  | all
  deriving BEq, DecidableEq

structure UnexpandOptions where
  stops : ExpandStops := .periodic TabWidth.eight
  scope : UnexpandScope := .leading
  firstOnly : Bool := false
  files : List String := []

private def unexpandParse (args : List String) : Except String UnexpandOptions :=
  go {} false args
where
  go (opts : UnexpandOptions) (literal : Bool) : List String → Except String UnexpandOptions
    | [] => .ok opts
    | arg :: rest =>
      if literal then go { opts with files := opts.files ++ [arg] } true rest
      else if arg == "--" then go opts true rest
      else if arg == "-" || !arg.startsWith "-" then
        go { opts with files := opts.files ++ [arg] } false rest
      else if arg == "--all" then go { opts with scope := if opts.firstOnly then .leading else .all } false rest
      else if arg == "--first-only" then go { opts with scope := .leading, firstOnly := true } false rest
      else if arg == "--tabs" || arg == "-t" then
        match rest with
        | [] => .error s!"option '{arg}' requires an argument"
        | value :: tail =>
            (parseExpandStops value).bind fun stops =>
              go { opts with stops := stops, scope := if opts.firstOnly then .leading else .all } false tail
      else if arg.startsWith "--tabs=" then
        (parseExpandStops (arg.drop "--tabs=".length).toString).bind fun stops =>
          go { opts with stops := stops, scope := if opts.firstOnly then .leading else .all } false rest
      else if arg.startsWith "--" then .error s!"unrecognized option '{arg}'"
      else if arg.toList.length > 1 && (arg.toList[1]!).isDigit then
        (parseExpandStops (arg.drop 1).toString).bind fun stops =>
          go { opts with stops := stops, scope := if opts.firstOnly then .leading else .all } false rest
      else
        match short opts (arg.drop 1).toString.toList with
        | .ok next => go next false rest
        | .error message => .error message
  short (opts : UnexpandOptions) : List Char → Except String UnexpandOptions
    | [] => .ok opts
    | 'a' :: tail => short { opts with scope := if opts.firstOnly then .leading else .all } tail
    | 't' :: tail => (parseExpandStops (String.ofList tail)).map fun stops =>
        { opts with stops := stops, scope := if opts.firstOnly then .leading else .all }
    | c :: _ => .error s!"invalid option -- '{c}'"

/-- Pending spaces end at a tab stop or a nonblank byte. -/
structure UnexpandState where
  column : Nat := 0
  pending : Nat := 0
  leading : Bool := true
  utf8 : TabUtf8 := {}
  converted : Bool := false

private def spaceByte : UInt8 := ' '.toNat.toUInt8

private def appendSpaces (output : ByteArray) (count : Nat) : ByteArray := Id.run do
  let mut result := output
  for _ in [:count] do result := result.push spaceByte
  return result

namespace UnexpandState

/-- The cursor already includes spaces waiting for a conversion decision. -/
private def runStart (s : UnexpandState) : Nat := s.column - s.pending

private def endsAtStop (s : UnexpandState) (stops : ExpandStops) : Bool :=
  s.column == stops.next s.runStart

private def addSpace (s : UnexpandState) : UnexpandState :=
  { s with column := s.column + 1, pending := s.pending + 1 }

private theorem addSpace_preserves_start (s : UnexpandState) :
    s.addSpace.runStart = s.runStart :=
  Nat.add_sub_add_right s.column 1 s.pending

/-- A lone space at a stop can still become a tab if the blank run continues.
After the last listed stop, every space must be emitted literally. -/
private def onSpace (s : UnexpandState) (stops : ExpandStops) (out : ByteArray) :
    UnexpandState × ByteArray :=
  let s := { s with column := s.utf8.finishColumn s.column, utf8 := {} }
  if !stops.hasNext s.column then
    ({ s with column := s.column + 1, pending := 0, converted := false },
     (appendSpaces out s.pending).push spaceByte)
  else
    let (s, out) :=
      if s.pending > 0 && s.endsAtStop stops then
        ({ s with pending := 0, converted := true }, out.push Ascii.Control.ht.byte)
      else (s, out)
    let next := s.addSpace
    if next.endsAtStop stops && (next.pending > 1 || s.column == 0) then
      ({ next with pending := 0, converted := true }, out.push Ascii.Control.ht.byte)
    else (next, out)

/-- An existing tab absorbs pending spaces inside its interval. Preserve
a single space that reached the final explicit stop before the tab. -/
private def onTab (s : UnexpandState) (stops : ExpandStops) (convert : Bool)
    (out : ByteArray) : UnexpandState × ByteArray :=
  let out :=
    if !convert || !stops.hasNext s.runStart then appendSpaces out s.pending
    else if s.pending > 0 && s.endsAtStop stops then
      if stops.hasNext s.column then out.push Ascii.Control.ht.byte
      else if s.pending == 1 then out.push spaceByte
      else out
    else out
  let next := stops.next (s.utf8.finishColumn s.column)
  ({ column := next, leading := s.leading, converted := true }, out.push Ascii.Control.ht.byte)

/-- Flush before a nonblank byte or at EOF using the same final-stop rule. -/
private def flush (s : UnexpandState) (stops : ExpandStops) (out : ByteArray) : ByteArray :=
  if s.pending == 1 && s.converted && s.endsAtStop stops && stops.hasNext s.column then
    out.push Ascii.Control.ht.byte
  else appendSpaces out s.pending

private def step (s : UnexpandState) (opts : UnexpandOptions) (unicode : Bool)
    (out : ByteArray) (byte : UInt8) : UnexpandState × ByteArray :=
  let convert := opts.scope == .all || s.leading
  if byte == spaceByte && convert then s.onSpace opts.stops out
  else if byte == Ascii.Control.ht.byte then s.onTab opts.stops convert out
  else
    let next := TabColumnState.advanceNonTab ⟨s.column, s.utf8⟩ byte unicode
    let leading := byte == Ascii.Control.lf.byte
    ({ column := next.column, utf8 := next.utf8, leading }, (s.flush opts.stops out).push byte)

end UnexpandState

/-- A chunk transformation with pending space state independent of the chunk size. -/
def unexpandChunk (opts : UnexpandOptions) (unicode : Bool) (state : UnexpandState)
    (input : ByteArray) : UnexpandState × ByteArray :=
  input.foldl (β := UnexpandState × ByteArray)
    (fun acc byte => acc.1.step opts unicode acc.2 byte) (state, ByteArray.empty)

theorem unexpandChunk_empty (opts : UnexpandOptions) (unicode : Bool)
    (state : UnexpandState) :
    unexpandChunk opts unicode state ByteArray.empty = (state, ByteArray.empty) := rfl

/-- Flush a final partial blank run using the same tab-stop rule as a line end. -/
def unexpandFinish (opts : UnexpandOptions) (state : UnexpandState) : ByteArray :=
  state.flush opts.stops ByteArray.empty

theorem unexpandFinish_noPending (opts : UnexpandOptions) (state : UnexpandState)
    (h : state.pending = 0) : unexpandFinish opts state = ByteArray.empty := by
  simp [unexpandFinish, UnexpandState.flush, h, appendSpaces]

-- A high byte is data. A pending single space before a tab is preserved
-- at the last listed stop, but becomes a tab when further stops exist.
#guard
  let finite : UnexpandOptions := { stops := .listed #[⟨1, by decide⟩, ⟨2, by decide⟩] none, scope := .all }
  let periodic : UnexpandOptions := { stops := .periodic ⟨2, by decide⟩, scope := .all }
  let check := fun opts =>
    let (s, a) := unexpandChunk opts true {} ⟨#[0xff, 32]⟩
    let (_, b) := unexpandChunk opts true s ⟨#[9]⟩
    a ++ b
  check finite == ⟨#[0xff, 32, 9]⟩ && check periodic == ⟨#[0xff, 9, 9]⟩

#guard
  let opts : UnexpandOptions := { stops := .periodic ⟨2, by decide⟩ }
  let (s, out) := unexpandChunk opts true {} ⟨#[8, 32, 32, 10, 32, 32, 32]⟩
  out ++ unexpandFinish opts s == ⟨#[8, 32, 32, 10, 9, 32]⟩

def runUnexpand : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "unexpand [OPTION]... [FILE]..." args then
    return code
  let opts ← match unexpandParse args with
    | .ok value => pure value
    | .error message => reportError prog message; return exitFail
  let paths := operandsOrStdin opts.files
  let unicode ← unicodeLocale
  let mut failed := false
  let chunk : ByteChunkSize := .sixtyFourKiB
  for path in paths do
    try
      let transducer : ByteStreamTransducer UnexpandState Unit :=
        { initial := {}
          step := unexpandChunk opts unicode
          finish := fun state => (unexpandFinish opts state, ()) }
      discard <| runByteStream path chunk transducer
    catch error =>
      reportFileError prog path error
      failed := true
  return if failed then exitFail else exitOk

/-- Standalone entry point for `unexpand`. -/
abbrev UnexpandApplet := AppletTag "unexpand" runUnexpand

end Lutils
