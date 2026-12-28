-- SPDX-License-Identifier: Apache-2.0
/- Shared UTF-8 display-column tracking for tab-aware applets. -/
import Init.Data.String.Decode
import Lutils.Shared.Ascii
import Lutils.Shared.UnicodeWidth

namespace Lutils

/-- A prefix records the expected sequence length and the bytes already
read. A complete sequence goes straight to Lean's checked UTF-8 decoder. -/
inductive TabUtf8.Prefix where
  | empty
  | twoLead (a : UInt8)
  | threeLead (a : UInt8)
  | threePair (a b : UInt8)
  | fourLead (a : UInt8)
  | fourPair (a b : UInt8)
  | fourTriple (a b c : UInt8)

/-- Decoder state carried across input chunks. -/
structure TabUtf8 where
  pending : TabUtf8.Prefix := .empty

namespace TabUtf8

/-- Continuations whose display width is still undecided. -/
def seen (utf8 : TabUtf8) : Nat :=
  match utf8.pending with
  | .empty | .twoLead _ | .threeLead _ | .fourLead _ => 0
  | .threePair .. | .fourPair .. => 1
  | .fourTriple .. => 2

theorem seen_le_two (utf8 : TabUtf8) : utf8.seen ≤ 2 := by
  unfold seen
  cases utf8.pending <;> simp

private def asciiLimit : Nat := 0x80
private def firstMultibyteLead : UInt8 := 0xc2
private def lastMultibyteLead : UInt8 := 0xf4

/-- The prefix bits alone would also admit C0/C1 (always overlong) and
F5–F7 (above U+10FFFF). Count those bytes immediately as malformed. -/
private def start (byte : UInt8) : TabUtf8 :=
  if byte < firstMultibyteLead || lastMultibyteLead < byte then {}
  else
    match ByteArray.utf8DecodeChar?.parseFirstByte byte with
    | .oneMore => ⟨.twoLead byte⟩
    | .twoMore => ⟨.threeLead byte⟩
    | .threeMore => ⟨.fourLead byte⟩
    | .invalid | .done => {}

private theorem start_seen (byte : UInt8) : (start byte).seen = 0 := by
  unfold start
  split
  · rfl
  · cases ByteArray.utf8DecodeChar?.parseFirstByte byte <;> rfl

end TabUtf8

/-- When a control interrupts a scalar, count each unfinished byte as one
cell. The lead byte already advanced the column, leaving only continuations. -/
def TabUtf8.finishColumn (utf8 : TabUtf8) (column : Nat) : Nat := column + utf8.seen

/-- The transducer state is independent of its input buffer size. -/
structure TabColumnState where
  column : Nat := 0
  utf8 : TabUtf8 := {}

namespace TabColumnState

private def countByte (state : TabColumnState) : TabColumnState :=
  { column := state.utf8.finishColumn state.column + 1 }

/-- Replace the cell reserved for the lead byte with the scalar's actual
width. Malformed sequences consume one cell per byte. -/
private def complete (state : TabColumnState) : Option Char → TabColumnState
  | some c => { column := state.column + unicodeScalarCells c.toNat - 1 }
  | none => state.countByte

private theorem complete_le (state : TabColumnState) (decoded : Option Char) :
    let next := state.complete decoded
    next.column + next.utf8.seen ≤ state.column + state.utf8.seen + 1 := by
  cases decoded with
  | none => exact Nat.le_refl _
  | some c =>
    have := unicodeScalarCells_le_two c.toNat
    change state.column + unicodeScalarCells c.toNat - 1 ≤ _
    omega

open ByteArray.utf8DecodeChar? in
def advance (state : TabColumnState) (byte : UInt8) (unicode : Bool) : TabColumnState :=
  if !unicode || byte.toNat < TabUtf8.asciiLimit then state.countByte
  else if isInvalidContinuationByte byte then
    { state.countByte with utf8 := TabUtf8.start byte }
  else
    match state.utf8.pending with
    | .empty => state.countByte
    | .twoLead a => state.complete (assemble₂ a byte)
    | .threeLead a => { state with utf8 := ⟨.threePair a byte⟩ }
    | .threePair a b => state.complete (assemble₃ a b byte)
    | .fourLead a => { state with utf8 := ⟨.fourPair a byte⟩ }
    | .fourPair a b => { state with utf8 := ⟨.fourTriple a b byte⟩ }
    | .fourTriple a b c => state.complete (assemble₄ a b c byte)

end TabColumnState

/-- A newline resets the cursor, backspace stops at the left margin and
NUL occupies no cells. Each applet handles horizontal tabs separately. -/
def TabColumnState.advanceNonTab (state : TabColumnState) (byte : UInt8)
    (unicode : Bool) : TabColumnState :=
  if byte == Ascii.Control.lf.byte then {}
  else if byte == Ascii.Control.bs.byte then
    { column := state.utf8.finishColumn state.column - 1 }
  else if byte == Ascii.Control.nul.byte then
    { column := state.utf8.finishColumn state.column }
  else state.advance byte unicode

/-- ASCII consumes one display cell and resolves an incomplete UTF-8 prefix. -/
theorem TabColumnState.advance_ascii (state : TabColumnState) (byte : UInt8)
    (unicode : Bool) (h : byte.toNat < 128) :
    state.advance byte unicode =
      { state with column := state.column + state.utf8.seen + 1, utf8 := {} } := by
  simp [TabColumnState.advance, TabUtf8.asciiLimit, h, TabColumnState.countByte, TabUtf8.finishColumn]

/-- Counting pending bytes as single cells, one byte adds at most one column. -/
theorem TabColumnState.advance_le (state : TabColumnState) (byte : UInt8) (unicode : Bool) :
    let next := state.advance byte unicode
    next.column + next.utf8.seen ≤ state.column + state.utf8.seen + 1 := by
  simp only [TabColumnState.advance]
  split
  · exact Nat.le_refl _
  split
  · simp [TabColumnState.countByte, TabUtf8.start_seen, TabUtf8.finishColumn]
  cases h : state.utf8.pending <;> first
    | exact state.complete_le _
    | exact Nat.le_refl _
    | simp only [TabUtf8.seen, h] <;> omega

-- A split prefix of 界 may complete a wide scalar or be interrupted by ASCII.
#guard
  let pending := (({} : TabColumnState).advance 0xe7 true).advance 0x95 true
  (pending.advance 0x8c true).column == 2 && (pending.advance 0x41 true).column == 3

-- A combining acute accent takes back the cell reserved for its lead byte.
#guard ((({ column := 4 } : TabColumnState).advance 0xcc true).advance 0x81 true).column == 4

-- Check every possible first byte against the UTF-8 lead ranges.
#guard (List.range UInt8.size).all fun n =>
  let state := ({} : TabColumnState).advance n.toUInt8 true
  state.column == 1 && match state.utf8.pending with
    | .empty => n < 0xc2 || n > 0xf4
    | .twoLead _ => 0xc2 ≤ n && n ≤ 0xdf
    | .threeLead _ => 0xe0 ≤ n && n ≤ 0xef
    | .fourLead _ => 0xf0 ≤ n && n ≤ 0xf4
    | _ => false

-- Overlong encodings, a surrogate and a value above U+10FFFF each cost
-- one cell per byte. A fresh lead can interrupt an unfinished sequence.
#guard
  let cells := fun (bytes : List UInt8) =>
    (bytes.foldl (fun s b => TabColumnState.advance s b true) {}).column
  cells [0xc2, 0x80] == 1 &&
    cells [0xe0, 0x80, 0x80] == 3 &&
    cells [0xed, 0xa0, 0x80] == 3 &&
    cells [0xf0, 0x80, 0x80, 0x80] == 4 &&
    cells [0xf0, 0x9f, 0x98, 0x80] == 2 &&
    cells [0xf4, 0x8f, 0xbf, 0xbf] == 1 &&
    cells [0xf4, 0x90, 0x80, 0x80] == 4 &&
    cells [0xf0, 0x9f, 0xcc, 0x81] == 2

#guard
  let start : TabColumnState := {}
  let pending := (start.advance 0xf0 true).advance 0x9f true
  (start.advanceNonTab 8 true).column == 0 &&
    (pending.advance 0x80 false).column == 3 &&
    (pending.advanceNonTab 8 true).column == 1 &&
    (pending.advanceNonTab 0 true).column == 2 &&
    (pending.advanceNonTab 10 true).column == 0

end Lutils
