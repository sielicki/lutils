-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ascii
import Lutils.Shared.TextApplet

namespace Lutils

private abbrev rowCount := 16
private abbrev columnCount := 8
private abbrev Code := Fin 128

/-- The chart is column-major. Each column has one common high hex digit. -/
private def asciiCode (row : Fin rowCount) (col : Fin columnCount) : Code :=
  ⟨col.val * rowCount + row.val, by
    have hr := row.isLt
    have hc := col.isLt
    unfold rowCount at hr ⊢
    unfold columnCount at hc
    omega⟩

/-- Each ASCII code occurs at exactly one position in the table. -/
private theorem asciiCode_unique (code : Code) :
    ∃ row : Fin rowCount, ∃ col : Fin columnCount, ∀ r c,
      asciiCode r c = code ↔ r = row ∧ c = col := by
  unfold rowCount columnCount
  obtain ⟨n, hn⟩ := code
  refine ⟨⟨n % 16, by omega⟩, ⟨n / 16, by omega⟩, ?_⟩
  rintro ⟨r, hr⟩ ⟨c, _⟩
  simp only [asciiCode, rowCount, Fin.mk.injEq]
  omega

/-- BusyBox spells line feed NL and pads control names to three columns. -/
private def controlLabel (control : Ascii.Control) : String :=
  let name := if control == .lf then "NL" else control.mnemonic
  name ++ TextApplet.spaces (3 - name.length)

/-- Size a decimal field for the last code in its column. The first
column needs only a leading margin, the others need a two-space gap. -/
private def decimalWidth (col : Fin columnCount) : Nat :=
  let lastRow : Fin rowCount := ⟨rowCount - 1, by decide⟩
  let digits := (toString (asciiCode lastRow col).val).length
  digits + if col.val == 0 then 1 else 2

private def asciiCell (row : Fin rowCount) (col : Fin columnCount) : String :=
  let code := (asciiCode row col).val
  let label := match Ascii.Control.ofByte? code.toUInt8 with
    | some control => controlLabel control
    | none => String.singleton (Char.ofNat code)
  let hex := hexEncode (ByteArray.empty.push code.toUInt8)
  padLeft (decimalWidth col) ' ' (toString code) ++ " " ++ hex ++ " " ++ label

private def asciiRow (row : Fin rowCount) : String :=
  String.join (List.ofFn (asciiCell row))

#guard controlLabel .lf == "NL " && controlLabel .esc == "ESC"
#guard List.ofFn decimalWidth == [3, 4, 4, 4, 4, 4, 5, 5]

#guard asciiRow 0 ==
  "  0 00 NUL  16 10 DLE  32 20    48 30 0  64 40 @  80 50 P   96 60 `  112 70 p"
#guard asciiRow 15 ==
  " 15 0f SI   31 1f US   47 2f /  63 3f ?  79 4f O  95 5f _  111 6f o  127 7f DEL"

def runAscii : Applet := TextApplet.run "ascii" fun _ => do
  IO.println "Dec Hex    Dec Hex    Dec Hex  Dec Hex  Dec Hex  Dec Hex   Dec Hex   Dec Hex"
  for row in List.finRange rowCount do
    IO.println (asciiRow row)
  return exitOk

abbrev AsciiApplet := AppletTag "ascii" runAscii

end Lutils
