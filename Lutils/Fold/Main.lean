-- SPDX-License-Identifier: Apache-2.0
/- fold utility implementation. -/
import Lutils.Shared.TextApplet
import Lutils.Shared.UnicodeWidth

namespace Lutils

private def foldColumn (column : Nat) (c : Char) : Nat :=
  match c with
  | '\t' => (column / 8 + 1) * 8
  | '\r' => 0
  | '\x08' => column - 1
  | _ => column + unicodeScalarCells c.toNat

private def foldColumns (text : String) (width : Nat) : String := Id.run do
  let mut out := ""
  let mut column := 0
  for c in text.toList do
    if c == '\n' then
      column := 0
    else
      if column > 0 && foldColumn column c > width then
        out := out.push '\n'
        column := 0
      column := foldColumn column c
    out := out.push c
  return out

private def foldBytes (data : ByteArray) (width : Nat) : ByteArray := Id.run do
  let mut output := ByteArray.empty
  let mut column := 0
  for byte in data do
    if byte == 10 then
      column := 0
    else
      if column == width then
        output := output.push 10
        column := 0
      column := column + 1
    output := output.push byte
  return output

def runFold : Applet := TextApplet.run "fold [-b] [-w WIDTH] [FILE]..." fun args => do
  let opts ← TextApplet.parse args ["-b", "--bytes"] ["-w", "--width"]
  let width ← TextApplet.width opts "80"
  for file in operandsOrStdin opts.operands do
    if opts.has "-b" || opts.has "--bytes" then
      writeStdout (foldBytes (← readOperandBytes file) width)
    else
      putStr (foldColumns (← readOperandText file) width)
  return exitOk

/-- Standalone entry point for `fold`. -/
abbrev FoldApplet := AppletTag "fold" runFold

end Lutils
