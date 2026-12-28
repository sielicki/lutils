-- SPDX-License-Identifier: Apache-2.0
/- Shared UTF-8 display-column tracking for tab-aware applets. -/
import Lutils.Shared.Ascii
import Lutils.Shared.UnicodeWidth

namespace Lutils

/-- Minimal UTF-8 decoder state carried across input chunks. -/
structure TabUtf8 where
  remaining : Nat := 0
  value : Nat := 0
  minimum : Nat := 0
  seen : Nat := 0

/-- When a control interrupts a scalar, count each unfinished byte as one
cell. The lead byte already advanced the column, leaving only continuations. -/
def TabUtf8.finishColumn (utf8 : TabUtf8) (column : Nat) : Nat := column + utf8.seen

/-- The transducer state is independent of its input buffer size. -/
structure TabColumnState where
  column : Nat := 0
  utf8 : TabUtf8 := {}

def TabColumnState.advance (state : TabColumnState) (byte : UInt8)
    (unicode : Bool) : TabColumnState :=
  let b := byte.toNat
  let single : TabColumnState := { column := state.utf8.finishColumn state.column + 1 }
  if !unicode || b < 128 then single
  else if state.utf8.remaining > 0 && 128 ≤ b && b < 192 then
    let scalar := state.utf8.value * 64 + b % 64
    if state.utf8.remaining > 1 then
      let decoder := { state.utf8 with
        remaining := state.utf8.remaining - 1
        value := scalar
        seen := state.utf8.seen + 1 }
      { state with utf8 := decoder }
    else if scalar ≥ state.utf8.minimum && scalar ≤ 0x10ffff &&
        !(0xd800 ≤ scalar && scalar ≤ 0xdfff) then
      { column := state.column + unicodeScalarCells scalar - 1 }
    else single
  else if 194 ≤ b && b ≤ 223 then
    { single with utf8 := { remaining := 1, value := b % 32, minimum := 128 } }
  else if 224 ≤ b && b ≤ 239 then
    { single with utf8 := { remaining := 2, value := b % 16, minimum := 2048 } }
  else if 240 ≤ b && b ≤ 244 then
    { single with utf8 := { remaining := 3, value := b % 8, minimum := 65536 } }
  else single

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
  simp [TabColumnState.advance, TabUtf8.finishColumn, h]

/-- Counting pending bytes as single cells, one byte adds at most one column. -/
theorem TabColumnState.advance_le (state : TabColumnState) (byte : UInt8) (unicode : Bool) :
    let next := state.advance byte unicode
    next.column + next.utf8.seen ≤ state.column + state.utf8.seen + 1 := by
  have := unicodeScalarCells_le_two (state.utf8.value * 64 + byte.toNat % 64)
  simp only [TabColumnState.advance, TabUtf8.finishColumn]
  repeat' split
  all_goals simp <;> omega

-- A split prefix of 界 may complete a wide scalar or be interrupted by ASCII.
#guard
  let pending := (({} : TabColumnState).advance 0xe7 true).advance 0x95 true
  (pending.advance 0x8c true).column == 2 && (pending.advance 0x41 true).column == 3

-- A combining acute accent takes back the cell reserved for its lead byte.
#guard ((({ column := 4 } : TabColumnState).advance 0xcc true).advance 0x81 true).column == 4

#guard
  let start : TabColumnState := {}
  let pending := (start.advance 0xf0 true).advance 0x9f true
  (start.advanceNonTab 8 true).column == 0 &&
    (pending.advanceNonTab 8 true).column == 1 &&
    (pending.advanceNonTab 0 true).column == 2 &&
    (pending.advanceNonTab 10 true).column == 0

end Lutils
