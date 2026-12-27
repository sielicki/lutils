-- SPDX-License-Identifier: Apache-2.0
/- nl utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

def runNl : Applet := TextApplet.run "nl [-b a|t|n] [-w WIDTH] [-s SEP] [FILE]..." fun args => do
  let opts ← TextApplet.parse args [] ["-b", "-w", "-s", "-v", "-i"]
  let style := opts.get "-b" "t"
  unless ["a", "t", "n"].contains style do throw (IO.userError "invalid numbering style")
  let width ← TextApplet.width opts "6"
  let separator := opts.get "-s" "\t"
  let mut number ← TextApplet.natural (opts.get "-v" "1")
  let step ← TextApplet.natural (opts.get "-i" "1")
  for file in operandsOrStdin opts.operands do
    let (lines, finalNl) := linesOf (← readOperandText file)
    let mut numbered := #[]
    for line in lines do
      if style == "a" || (style == "t" && !line.isEmpty) then
        numbered := numbered.push (padLeft width ' ' (toString number) ++ separator ++ line)
        number := number + step
      else
        numbered := numbered.push (TextApplet.spaces (width + separator.length) ++ line)
    putStr (unlinesOf numbered.toList finalNl)
  return exitOk

/-- Standalone entry point for `nl`. -/
abbrev NlApplet := AppletTag "nl" runNl

end Lutils
