-- SPDX-License-Identifier: Apache-2.0
/- fmt utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

private def formatText (text : String) (width : Nat) : String := Id.run do
  let mut output := ""
  let mut current := ""
  for line in (linesOf text).1 do
    let words := wordsOf line
    if words.isEmpty then
      if !current.isEmpty then output := output ++ current ++ "\n"
      current := ""
      output := output.push '\n'
    for word in words do
      if !current.isEmpty && current.length + 1 + word.length > width then
        output := output ++ current ++ "\n"
        current := ""
      current := if current.isEmpty then word else current ++ " " ++ word
  if !current.isEmpty then output := output ++ current ++ "\n"
  return output

def runFmt : Applet := TextApplet.run "fmt [-w WIDTH] [FILE]..." fun args => do
  let opts ← TextApplet.parse args [] ["-w", "--width"]
  let width ← TextApplet.width opts "75"
  for file in operandsOrStdin opts.operands do
    putStr (formatText (← readOperandText file) width)
  return exitOk

/-- Standalone entry point for `fmt`. -/
abbrev FmtApplet := AppletTag "fmt" runFmt

end Lutils
