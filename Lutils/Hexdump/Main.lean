-- SPDX-License-Identifier: Apache-2.0
/-
Usage: hexdump [-C|-b|-x] [-v] [FILE]...
The display flags also accept --canonical, --one-byte-octal and --two-bytes-hex.
Use -v or --no-squeezing to print repeated rows in full.
-/
import Lutils.Shared.Dump

namespace Lutils

private def hexdumpUsage : String :=
  "hexdump [-C|--canonical|-b|--one-byte-octal|-x|--two-bytes-hex] [-v|--no-squeezing] [FILE]..."

def runHexdump : Applet := TextApplet.run hexdumpUsage fun args => do
  let opts ← TextApplet.parse args
    ["-C", "--canonical", "-b", "--one-byte-octal", "-x", "--two-bytes-hex", "-v", "--no-squeezing"] []
  let style := if opts.has "-C" || opts.has "--canonical" then Dump.Style.canonical
               else if opts.has "-b" || opts.has "--one-byte-octal" then .octBytes
               else .hexWords
  let address := Dump.Address.hex (if style == .canonical then 8 else 7)
  let layout := if style == .hexWords && (opts.has "-x" || opts.has "--two-bytes-hex") then
                  Dump.Layout.hexdumpHex
                else .hexdump
  Dump.display opts.operands style address (opts.has "-v" || opts.has "--no-squeezing") layout
  return exitOk

/-- Standalone entry point for `hexdump`. -/
abbrev HexdumpApplet := AppletTag "hexdump" runHexdump

end Lutils
