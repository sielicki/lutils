-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

private def asciiCell (code : Nat) : String := Id.run do
  let controls := #["NUL", "SOH", "STX", "ETX", "EOT", "ENQ", "ACK", "BEL",
                    "BS ", "HT ", "NL ", "VT ", "FF ", "CR ", "SO ", "SI ",
                    "DLE", "DC1", "DC2", "DC3", "DC4", "NAK", "SYN", "ETB",
                    "CAN", "EM ", "SUB", "ESC", "FS ", "GS ", "RS ", "US "]
  let label := if let some name := controls[code]? then name
               else if code == 127 then "DEL"
               else String.singleton (Char.ofNat code)
  let width := if code < 16 then 3 else if code < 96 then 4 else 5
  let hex := hexEncode (ByteArray.empty.push code.toUInt8)
  return padLeft width ' ' (toString code) ++ " " ++ hex ++ " " ++ label

def runAscii : Applet := TextApplet.run "ascii" fun _ => do
  IO.println "Dec Hex    Dec Hex    Dec Hex  Dec Hex  Dec Hex  Dec Hex   Dec Hex   Dec Hex"
  for row in [:16] do
    IO.println (String.join ((List.range 8).map fun col => asciiCell (col * 16 + row)))
  return exitOk

abbrev AsciiApplet := AppletTag "ascii" runAscii

end Lutils
