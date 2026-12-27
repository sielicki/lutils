-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

private def asciiCode (row : Fin 16) (col : Fin 8) : Fin 128 :=
  ⟨col.val * 16 + row.val, by omega⟩

/-- Each ASCII code occurs at exactly one position in the table. -/
private theorem asciiCode_unique (code : Fin 128) :
    ∃ row : Fin 16, ∃ col : Fin 8, ∀ r c, asciiCode r c = code ↔ r = row ∧ c = col := by
  obtain ⟨n, hn⟩ := code
  refine ⟨⟨n % 16, by omega⟩, ⟨n / 16, by omega⟩, ?_⟩
  rintro ⟨r, hr⟩ ⟨c, _⟩
  simp only [asciiCode, Fin.mk.injEq]
  omega

private def controlNames : Vector String 32 :=
  #v["NUL", "SOH", "STX", "ETX", "EOT", "ENQ", "ACK", "BEL",
     "BS ", "HT ", "NL ", "VT ", "FF ", "CR ", "SO ", "SI ",
     "DLE", "DC1", "DC2", "DC3", "DC4", "NAK", "SYN", "ETB",
     "CAN", "EM ", "SUB", "ESC", "FS ", "GS ", "RS ", "US "]

private def asciiCell (value : Fin 128) : String :=
  let code := value.val
  let label :=
    if h : code < 32 then controlNames.get ⟨code, h⟩
    else if code == 127 then "DEL"
    else String.singleton (Char.ofNat code)
  let width := if code < 16 then 3 else if code < 96 then 4 else 5
  let hex := hexEncode (ByteArray.empty.push code.toUInt8)
  padLeft width ' ' (toString code) ++ " " ++ hex ++ " " ++ label

private def asciiRow (row : Fin 16) : String :=
  String.join (List.ofFn fun col => asciiCell (asciiCode row col))

#guard asciiRow 0 ==
  "  0 00 NUL  16 10 DLE  32 20    48 30 0  64 40 @  80 50 P   96 60 `  112 70 p"
#guard asciiRow 15 ==
  " 15 0f SI   31 1f US   47 2f /  63 3f ?  79 4f O  95 5f _  111 6f o  127 7f DEL"

def runAscii : Applet := TextApplet.run "ascii" fun _ => do
  IO.println "Dec Hex    Dec Hex    Dec Hex  Dec Hex  Dec Hex  Dec Hex   Dec Hex   Dec Hex"
  for row in List.finRange 16 do
    IO.println (asciiRow row)
  return exitOk

abbrev AsciiApplet := AppletTag "ascii" runAscii

end Lutils
